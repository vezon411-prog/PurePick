import Foundation
import SwiftUI
import Photos

enum SessionScope: Identifiable, Equatable {
    case lens(FilterLens)
    case month(MonthSlice)
    case iceboxReview([String])

    var id: String {
        switch self {
        case .lens(let l): return "lens_\(l.rawValue)"
        case .month(let m): return "month_\(m.id)"
        case .iceboxReview(let ids): return "icebox_\(ids.joined(separator: "_"))"
        }
    }

    var navigationTitle: String {
        switch self {
        case .lens(let l): return l.title
        case .month(let m): return m.displayTitle
        case .iceboxReview: return "冰盒冷却复审"
        }
    }
}

@MainActor
final class DeckSessionViewModel: ObservableObject {
    let scope: SessionScope
    private let library: PhotoLibraryService
    private let ledger: DecisionLedgerStore

    @Published private(set) var queue: [AssetStub] = []
    @Published private(set) var currentIndex: Int = 0
    @Published private(set) var currentXRay: AssetXRayReport?
    @Published var isXRayEnabled: Bool = true

    // 30 帧微冲刺状态
    let sprintGoal: Int = 30
    @Published private(set) var sprintStepCount: Int = 0
    @Published private(set) var sprintStagedBytes: Int64 = 0
    @Published var showSprintMilestone: Bool = false

    // 同刻擂台触发状态
    @Published var activeArenaCluster: MomentCluster?

    private var xrayTask: Task<Void, Never>?

    init(scope: SessionScope, library: PhotoLibraryService, ledger: DecisionLedgerStore) {
        self.scope = scope
        self.library = library
        self.ledger = ledger
        rebuildQueue()
    }

    var currentStub: AssetStub? {
        guard currentIndex >= 0, currentIndex < queue.count else { return nil }
        return queue[currentIndex]
    }

    var nextStub: AssetStub? {
        let nextIdx = currentIndex + 1
        guard nextIdx >= 0, nextIdx < queue.count else { return nil }
        return queue[nextIdx]
    }

    var isSessionCompleted: Bool {
        currentIndex >= queue.count
    }

    var progressText: String {
        guard !queue.isEmpty else { return "0 / 0" }
        return "\(min(currentIndex + 1, queue.count)) / \(queue.count)"
    }

    var sprintProgressRatio: Double {
        Double(sprintStepCount % sprintGoal) / Double(sprintGoal)
    }

    /// 检测当前卡片是否处于存在 >=2 张未审照片的“同刻连拍簇”中
    var availableMomentCluster: MomentCluster? {
        guard let stub = currentStub,
              let rawCluster = library.clusterByAssetID[stub.id] else {
            return nil
        }
        let remaining = rawCluster.assets.filter { item in
            item.id == stub.id || ledger.isUnreviewed(item.id)
        }
        guard remaining.count >= 2 else { return nil }
        return MomentCluster(id: rawCluster.id, assets: remaining, startDate: rawCluster.startDate)
    }

    // MARK: - 构建待审队列（仅筛选，零自动删除）

    func rebuildQueue() {
        let candidates: [AssetStub]
        switch scope {
        case .lens(let filter):
            let unreviewed = library.allStubs.filter { ledger.isUnreviewed($0.id) }
            switch filter {
            case .allUnreviewed:
                candidates = unreviewed
            case .screenshotsOnly:
                candidates = unreviewed.filter { $0.mediaKind == .screenshot }
            case .videosAndHighMP:
                candidates = unreviewed.filter { $0.isHighPixelOrVideo }
            case .livePhotosOnly:
                candidates = unreviewed.filter { $0.mediaKind == .livePhoto }
            case .randomSprint30:
                candidates = Array(unreviewed.shuffled().prefix(30))
            }
        case .month(let slice):
            let idSet = Set(slice.assetIDs)
            candidates = library.allStubs.filter { idSet.contains($0.id) && ledger.isUnreviewed($0.id) }
        case .iceboxReview(let ids):
            candidates = ids.compactMap { library.stubsByID[$0] }
        }

        self.queue = candidates
        self.currentIndex = 0
        refreshCurrentCardContext()
    }

    // MARK: - 用户四向自主手势动作

    func decideKeepCurrent() {
        guard let stub = currentStub else { return }
        HapticEngine.shared.keepConfirmed()
        ledger.markKept(stub.id, recordUndo: true)
        advanceAfterDecision(addedTrashBytes: 0)
    }

    func decideStageTrashCurrent() {
        guard let stub = currentStub else { return }
        HapticEngine.shared.trashStaged()

        var estimated: Int64 = 0
        if let xray = currentXRay, xray.assetID == stub.id {
            estimated = xray.fileSizeBytes
        } else if let phAsset = library.asset(for: stub.id) {
            estimated = AssetXRayAnalyzer.quickEstimatedBytes(for: phAsset)
        }

        ledger.stageForTrash(stub.id, estimatedBytes: estimated, sourceTag: "单张自主左滑", recordUndo: true)
        advanceAfterDecision(addedTrashBytes: estimated)
    }

    func decideFreezeIceboxCurrent() {
        guard let stub = currentStub else { return }
        HapticEngine.shared.iceboxFrozen()
        ledger.freezeInIcebox(stub.id, cooldownHours: 24.0, recordUndo: true)
        advanceAfterDecision(addedTrashBytes: 0)
    }

    func toggleFavoriteOnCurrent() async {
        guard let stub = currentStub else { return }
        HapticEngine.shared.thresholdTick()
        let isFav = await library.toggleFavorite(for: stub.id)
        if let updated = library.stubsByID[stub.id] {
            queue[currentIndex] = updated
        } else if isFav != stub.isFavorite {
            queue[currentIndex] = AssetStub(
                id: stub.id,
                creationDate: stub.creationDate,
                year: stub.year,
                month: stub.month,
                yearMonthKey: stub.yearMonthKey,
                mediaKind: stub.mediaKind,
                pixelWidth: stub.pixelWidth,
                pixelHeight: stub.pixelHeight,
                duration: stub.duration,
                isFavorite: isFav,
                isHDR: stub.isHDR
            )
        }
    }

    func undoLastStep() {
        guard let undoneID = ledger.undoLastDecision() else { return }
        HapticEngine.shared.undoTriggered()

        if sprintStepCount > 0 {
            sprintStepCount -= 1
        }
        if let foundIndex = queue.firstIndex(where: { $0.id == undoneID }) {
            currentIndex = foundIndex
        } else if let stub = library.stubsByID[undoneID] {
            let insertAt = min(currentIndex, queue.count)
            queue.insert(stub, at: insertAt)
            currentIndex = insertAt
        }
        refreshCurrentCardContext()
    }

    func openMomentArena() {
        guard let cluster = availableMomentCluster else { return }
        HapticEngine.shared.thresholdTick()
        activeArenaCluster = cluster
    }

    private func isPendingInCurrentScope(_ assetID: String) -> Bool {
        switch scope {
        case .iceboxReview:
            return ledger.icebox[assetID] != nil || ledger.isUnreviewed(assetID)
        case .lens, .month:
            return ledger.isUnreviewed(assetID)
        }
    }

    /// 跨 Tab 或外部相册变动后同步队列：剔除已在其他入口审阅过的照片，空队列时自动补装
    func reconcileQueueWithLedger() {
        if queue.isEmpty {
            rebuildQueue()
            return
        }
        guard currentIndex < queue.count else { return }
        let head = Array(queue[0..<currentIndex])
        let filteredTail = queue[currentIndex..<queue.count].filter { stub in
            library.stubsByID[stub.id] != nil && isPendingInCurrentScope(stub.id)
        }
        queue = head + filteredTail
        refreshCurrentCardContext()
    }

    /// 擂台结束后自动跳过已在擂台中由用户亲手裁决过的照片
    func syncQueueAfterArenaDismissed() {
        reconcileQueueWithLedger()
    }

    // MARK: - 推进与预热

    private func advanceAfterDecision(addedTrashBytes: Int64) {
        sprintStepCount += 1
        sprintStagedBytes += addedTrashBytes
        currentIndex += 1

        if sprintStepCount > 0 && sprintStepCount % sprintGoal == 0 {
            ledger.recordSprintCompleted()
            HapticEngine.shared.sprintMilestoneReached()
            showSprintMilestone = true
        }
        refreshCurrentCardContext()
    }

    private func refreshCurrentCardContext() {
        xrayTask?.cancel()
        currentXRay = nil

        guard currentIndex < queue.count else { return }
        library.updateCachingWindow(around: currentIndex, in: queue)

        let currentID = queue[currentIndex].id
        let prefetchIDs = (currentIndex..<min(queue.count, currentIndex + 3)).map { queue[$0].id }

        xrayTask = Task { [weak self] in
            guard let self else { return }
            for (offset, targetID) in prefetchIDs.enumerated() {
                if Task.isCancelled { return }
                guard let phAsset = self.library.asset(for: targetID) else { continue }
                let report = await AssetXRayAnalyzer.shared.analyze(asset: phAsset)
                if Task.isCancelled { return }
                if offset == 0 && self.currentStub?.id == currentID {
                    self.currentXRay = report
                }
                self.ledger.updateStagedBytes(for: targetID, exactBytes: report.fileSizeBytes)
            }
        }
    }
}
