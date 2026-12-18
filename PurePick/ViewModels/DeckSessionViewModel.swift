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
        case .iceboxReview: return "待定照片重选"
        }
    }
}

@MainActor
final class DeckSessionViewModel: ObservableObject {
    let scope: SessionScope
    private let library: PhotoLibraryService
    private let ledger: DecisionLedgerStore
    private let permissions: DevicePermissionManager

    @Published private(set) var queue: [AssetStub] = []
    @Published private(set) var currentIndex: Int = 0
    @Published private(set) var currentXRay: AssetXRayReport?
    @Published var isXRayEnabled: Bool

    // 30 帧微冲刺状态
    let sprintGoal: Int = 30
    @Published private(set) var sprintStepCount: Int = 0
    @Published var showSprintMilestone: Bool = false

    // 同刻对比触发状态
    @Published var activeArenaCluster: MomentCluster?

    private var xrayTask: Task<Void, Never>?

    init(
        scope: SessionScope,
        library: PhotoLibraryService,
        ledger: DecisionLedgerStore,
        permissions: DevicePermissionManager
    ) {
        self.scope = scope
        self.library = library
        self.ledger = ledger
        self.permissions = permissions
        self.isXRayEnabled = permissions.defaultShowXRay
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

    var progressText: String {
        guard !queue.isEmpty else { return "0 / 0" }
        return "\(min(currentIndex + 1, queue.count)) / \(queue.count)"
    }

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

    private func buildCandidatesForScope() -> [AssetStub] {
        switch scope {
        case .lens(let filter):
            let unreviewed = library.allStubs.filter { ledger.isUnreviewed($0.id) }
            switch filter {
            case .allUnreviewed:
                return unreviewed
            case .screenshotsOnly:
                return unreviewed.filter { $0.mediaKind == .screenshot }
            case .videosAndHighMP:
                return unreviewed.filter { $0.isHighPixelOrVideo }
            case .livePhotosOnly:
                return unreviewed.filter { $0.mediaKind == .livePhoto }
            case .randomSprint30:
                return Array(unreviewed.shuffled().prefix(30))
            }
        case .month(let slice):
            let idSet = Set(slice.assetIDs)
            return library.allStubs.filter { idSet.contains($0.id) && ledger.isUnreviewed($0.id) }
        case .iceboxReview(let ids):
            return ids.compactMap { id in
                guard isPendingInCurrentScope(id) else { return nil }
                return library.stubsByID[id]
            }
        }
    }

    func rebuildQueue() {
        self.queue = buildCandidatesForScope()
        self.currentIndex = 0
        refreshCurrentCardContext()
    }

    func syncDefaultXRayPreference(_ newDefault: Bool) {
        self.isXRayEnabled = newDefault
    }

    // MARK: - 用户四向自主手势动作

    func decideKeepCurrent() {
        guard let stub = currentStub else { return }
        HapticEngine.shared.keepConfirmed()
        ledger.markKept(stub.id, recordUndo: true)
        advanceAfterDecision()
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

        ledger.stageForTrash(stub.id, estimatedBytes: estimated, sourceTag: "手动左滑待删", recordUndo: true)
        advanceAfterDecision()
    }

    func decideFreezeIceboxCurrent() {
        guard let stub = currentStub else { return }
        HapticEngine.shared.iceboxFrozen()
        ledger.freezeInIcebox(stub.id, cooldownHours: permissions.iceboxCooldownHours, recordUndo: true)
        advanceAfterDecision()
    }

    func toggleFavoriteOnCurrent() async {
        guard let stub = currentStub else { return }
        HapticEngine.shared.thresholdTick()
        let isFav = await library.toggleFavorite(for: stub.id)
        guard currentIndex >= 0, currentIndex < queue.count, queue[currentIndex].id == stub.id else { return }
        if let updated = library.stubsByID[stub.id] {
            queue[currentIndex] = updated
        } else if isFav != stub.isFavorite {
            queue[currentIndex] = stub.withFavorite(isFav)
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

    /// 跨 Tab / 擂台返回 / 暂存箱救回 / 重置历史后的双向队列对账
    func reconcileQueueWithLedger() {
        if queue.isEmpty || currentIndex >= queue.count {
            rebuildQueue()
            return
        }

        let head = Array(queue[0..<currentIndex])
        var filteredTail = queue[currentIndex..<queue.count].filter { stub in
            library.stubsByID[stub.id] != nil && isPendingInCurrentScope(stub.id)
        }

        // 若用户在暂存箱将照片退回待审、在设置中重置记录或新授权了部分照片，自动补齐到待审尾部
        if case .lens(.randomSprint30) = scope {
            // 随机 30 张保持固定抽样容量，不额外追加
        } else {
            let existingTailIDs = Set(filteredTail.map(\.id))
            let newlyEligible = buildCandidatesForScope().filter { !existingTailIDs.contains($0.id) }
            if !newlyEligible.isEmpty {
                filteredTail.append(contentsOf: newlyEligible)
            }
        }

        if filteredTail.isEmpty {
            queue = head
            currentIndex = head.count
        } else {
            queue = head + filteredTail
        }
        refreshCurrentCardContext()
    }

    func syncQueueAfterArenaDismissed() {
        reconcileQueueWithLedger()
    }

    // MARK: - 推进与预热

    private func advanceAfterDecision() {
        sprintStepCount += 1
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

        guard currentIndex < queue.count else {
            library.stopCachingWindow()
            return
        }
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
