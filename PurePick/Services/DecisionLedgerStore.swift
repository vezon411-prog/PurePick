import Foundation
import Combine

/// 本地原子持久化决策账本：严格保障每一项删除均源自用户的单次自主裁决
@MainActor
final class DecisionLedgerStore: ObservableObject {
    @Published private(set) var keptIDs: Set<String> = []
    @Published private(set) var stagedTrash: [String: StagedTrashEntry] = [:]
    @Published private(set) var icebox: [String: IceboxEntry] = [:]
    @Published private(set) var stats: LifetimeCleanupStats = LifetimeCleanupStats()
    @Published private(set) var undoStack: [UndoDecisionRecord] = []

    private let storageURL: URL
    private var saveTask: Task<Void, Never>?

    init(customDirectory: URL? = nil) {
        let baseDir: URL
        if let customDirectory {
            baseDir = customDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            baseDir = appSupport.appendingPathComponent("PurePick", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
        self.storageURL = baseDir.appendingPathComponent("decision_ledger_v2.json")
        loadFromDisk()
    }

    // MARK: - 派生状态查询

    var stagedTrashSorted: [StagedTrashEntry] {
        stagedTrash.values.sorted { $0.stagedAt > $1.stagedAt }
    }

    var stagedTotalBytes: Int64 {
        stagedTrash.values.reduce(0) { $0 + $1.estimatedBytes }
    }

    var iceboxSorted: [IceboxEntry] {
        icebox.values.sorted { $0.unlockAt < $1.unlockAt }
    }

    func unlockedIceboxEntries(at now: Date = Date()) -> [IceboxEntry] {
        iceboxSorted.filter { $0.isUnlocked(at: now) }
    }

    /// 判断某张照片是否尚处于“待审阅”状态（未保留、未在暂存箱、未在冰盒）
    func isUnreviewed(_ assetID: String) -> Bool {
        !keptIDs.contains(assetID) && stagedTrash[assetID] == nil && icebox[assetID] == nil
    }

    func currentState(of assetID: String) -> PreviousDecisionState {
        if keptIDs.contains(assetID) {
            return .kept
        } else if let trashed = stagedTrash[assetID] {
            return .staged(trashed)
        } else if let frozen = icebox[assetID] {
            return .frozen(frozen)
        }
        return .unreviewed
    }

    // MARK: - 用户单张自主裁决动作（无任何自动批量归类删除入口）

    func markKept(_ assetID: String, recordUndo: Bool = true) {
        let prev = currentState(of: assetID)
        let wasUnreviewed = isUnreviewed(assetID)

        stagedTrash.removeValue(forKey: assetID)
        icebox.removeValue(forKey: assetID)
        keptIDs.insert(assetID)

        if wasUnreviewed {
            stats.totalReviewedCount += 1
        }
        if recordUndo {
            pushUndo(UndoDecisionRecord(assetID: assetID, previousState: prev, didIncrementReviewedCount: wasUnreviewed))
        }
        scheduleSave()
    }

    func stageForTrash(_ assetID: String, estimatedBytes: Int64, sourceTag: String, recordUndo: Bool = true) {
        let prev = currentState(of: assetID)
        let wasUnreviewed = isUnreviewed(assetID)

        keptIDs.remove(assetID)
        icebox.removeValue(forKey: assetID)
        let entry = StagedTrashEntry(
            assetID: assetID,
            stagedAt: Date(),
            estimatedBytes: max(0, estimatedBytes),
            sourceTag: sourceTag
        )
        stagedTrash[assetID] = entry

        if wasUnreviewed {
            stats.totalReviewedCount += 1
        }
        if recordUndo {
            pushUndo(UndoDecisionRecord(assetID: assetID, previousState: prev, didIncrementReviewedCount: wasUnreviewed))
        }
        scheduleSave()
    }

    func freezeInIcebox(_ assetID: String, cooldownHours: Double = 24.0, recordUndo: Bool = true) {
        let prev = currentState(of: assetID)
        let wasUnreviewed = isUnreviewed(assetID)

        keptIDs.remove(assetID)
        stagedTrash.removeValue(forKey: assetID)
        let now = Date()
        let entry = IceboxEntry(
            assetID: assetID,
            frozenAt: now,
            unlockAt: now.addingTimeInterval(max(0.1, cooldownHours) * 3600.0)
        )
        icebox[assetID] = entry

        if wasUnreviewed {
            stats.totalReviewedCount += 1
        }
        if recordUndo {
            pushUndo(UndoDecisionRecord(assetID: assetID, previousState: prev, didIncrementReviewedCount: wasUnreviewed))
        }
        scheduleSave()
    }

    func updateStagedBytes(for assetID: String, exactBytes: Int64) {
        guard var existing = stagedTrash[assetID], exactBytes > 0, existing.estimatedBytes != exactBytes else { return }
        existing = StagedTrashEntry(
            assetID: existing.assetID,
            stagedAt: existing.stagedAt,
            estimatedBytes: exactBytes,
            sourceTag: existing.sourceTag
        )
        stagedTrash[assetID] = existing
        scheduleSave()
    }

    // MARK: - 救回、解冻与撤销

    func rescueFromTrash(_ assetID: String, markAsKept: Bool = true) {
        guard stagedTrash.removeValue(forKey: assetID) != nil else { return }
        if markAsKept {
            keptIDs.insert(assetID)
        }
        scheduleSave()
    }

    /// 批量恢复暂存箱全部照片（单次发布状态更新，避免多图循环重绘卡顿）
    func rescueAllFromTrash(markAsKept: Bool) {
        guard !stagedTrash.isEmpty else { return }
        let allIDs = Array(stagedTrash.keys)
        stagedTrash.removeAll()
        if markAsKept {
            keptIDs.formUnion(allIDs)
        } else {
            let decrement = min(stats.totalReviewedCount, allIDs.count)
            stats.totalReviewedCount -= decrement
        }
        scheduleSave()
    }

    func thawFromIcebox(_ assetID: String) {
        guard icebox.removeValue(forKey: assetID) != nil else { return }
        scheduleSave()
    }

    @discardableResult
    func undoLastDecision() -> String? {
        guard let last = undoStack.popLast() else { return nil }
        restoreState(for: last.assetID, to: last.previousState, decrementReviewed: last.didIncrementReviewedCount)
        return last.assetID
    }

    func restoreState(for assetID: String, to state: PreviousDecisionState, decrementReviewed: Bool) {
        keptIDs.remove(assetID)
        stagedTrash.removeValue(forKey: assetID)
        icebox.removeValue(forKey: assetID)

        switch state {
        case .unreviewed:
            break
        case .kept:
            keptIDs.insert(assetID)
        case .staged(let entry):
            stagedTrash[assetID] = entry
        case .frozen(let entry):
            icebox[assetID] = entry
        }

        if decrementReviewed && stats.totalReviewedCount > 0 {
            stats.totalReviewedCount -= 1
        }
        scheduleSave()
    }

    // MARK: - 系统删除确认后落账与外部同步

    func confirmSystemDeletionSucceeded(for deletedIDs: [String], fallbackBytesByID: [String: Int64] = [:]) {
        var freedBytes: Int64 = 0
        for id in deletedIDs {
            if let entry = stagedTrash.removeValue(forKey: id) {
                freedBytes += entry.estimatedBytes
            } else if let snapshotBytes = fallbackBytesByID[id] {
                // 防止 PhotoLibraryChangeObserver 抢先触发 reconcile 清理导致释放字节统计丢失
                freedBytes += snapshotBytes
            }
            keptIDs.remove(id)
            icebox.removeValue(forKey: id)
        }
        undoStack.removeAll { deletedIDs.contains($0.assetID) }
        stats.totalPurgedCount += deletedIDs.count
        stats.totalFreedBytes += freedBytes
        flushToDiskNow()
    }

    func recordSprintCompleted() {
        stats.completedSprintsCount += 1
        scheduleSave()
    }

    func reconcileWithLibrary(validAssetIDs: Set<String>) {
        let beforeTrashCount = stagedTrash.count
        let beforeIceboxCount = icebox.count
        let beforeKeptCount = keptIDs.count

        stagedTrash = stagedTrash.filter { validAssetIDs.contains($0.key) }
        icebox = icebox.filter { validAssetIDs.contains($0.key) }
        keptIDs = keptIDs.intersection(validAssetIDs)
        undoStack.removeAll { !validAssetIDs.contains($0.assetID) }

        if stagedTrash.count != beforeTrashCount
            || icebox.count != beforeIceboxCount
            || keptIDs.count != beforeKeptCount {
            scheduleSave()
        }
    }

    // MARK: - 磁盘持久化

    private func pushUndo(_ record: UndoDecisionRecord) {
        undoStack.append(record)
        if undoStack.count > 100 {
            undoStack.removeFirst(undoStack.count - 100)
        }
    }

    private func scheduleSave() {
        let snapshot = DecisionLedgerSnapshot(
            keptIDs: keptIDs,
            stagedTrash: stagedTrash,
            icebox: icebox,
            stats: stats
        )
        let url = storageURL
        saveTask?.cancel()
        saveTask = Task.detached(priority: .utility) {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            Self.writeSnapshot(snapshot, to: url)
        }
    }

    func flushToDiskNow() {
        saveTask?.cancel()
        let snapshot = DecisionLedgerSnapshot(
            keptIDs: keptIDs,
            stagedTrash: stagedTrash,
            icebox: icebox,
            stats: stats
        )
        Self.writeSnapshot(snapshot, to: storageURL)
    }

    private func loadFromDisk() {
        guard FileManager.default.fileExists(atPath: storageURL.path),
              let data = try? Data(contentsOf: storageURL),
              let decoded = try? JSONDecoder().decode(DecisionLedgerSnapshot.self, from: data) else {
            return
        }
        self.keptIDs = decoded.keptIDs
        self.stagedTrash = decoded.stagedTrash
        self.icebox = decoded.icebox
        self.stats = decoded.stats
    }

    nonisolated private static func writeSnapshot(_ snapshot: DecisionLedgerSnapshot, to url: URL) {
        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(snapshot) else { return }
        try? data.write(to: url, options: [.atomic])
    }
}
