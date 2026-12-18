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

    /// 当冰盒最早解锁时间发生变化时回调，用于同步端侧本地到期通知
    var onEarliestIceboxUnlockChanged: ((Date?) -> Void)?

    private let storageURL: URL
    private let backupURL: URL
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
        self.backupURL = baseDir.appendingPathComponent("decision_ledger_v2.backup.json")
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

    var earliestPendingIceboxUnlockDate: Date? {
        let now = Date()
        return icebox.values
            .filter { $0.unlockAt > now }
            .min(by: { $0.unlockAt < $1.unlockAt })?
            .unlockAt
    }

    func unlockedIceboxEntries(at now: Date = Date()) -> [IceboxEntry] {
        iceboxSorted.filter { $0.isUnlocked(at: now) }
    }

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
        let hadIcebox = icebox.removeValue(forKey: assetID) != nil

        stagedTrash.removeValue(forKey: assetID)
        keptIDs.insert(assetID)

        if wasUnreviewed {
            stats.totalReviewedCount += 1
        }
        if recordUndo {
            pushUndo(UndoDecisionRecord(assetID: assetID, previousState: prev, didIncrementReviewedCount: wasUnreviewed))
        }
        if hadIcebox {
            notifyIceboxScheduleUpdated()
        }
        scheduleSave()
    }

    func stageForTrash(_ assetID: String, estimatedBytes: Int64, sourceTag: String, recordUndo: Bool = true) {
        let prev = currentState(of: assetID)
        let wasUnreviewed = isUnreviewed(assetID)
        let hadIcebox = icebox.removeValue(forKey: assetID) != nil

        keptIDs.remove(assetID)
        stagedTrash[assetID] = StagedTrashEntry(
            assetID: assetID,
            stagedAt: Date(),
            estimatedBytes: max(0, estimatedBytes),
            sourceTag: sourceTag
        )

        if wasUnreviewed {
            stats.totalReviewedCount += 1
        }
        if recordUndo {
            pushUndo(UndoDecisionRecord(assetID: assetID, previousState: prev, didIncrementReviewedCount: wasUnreviewed))
        }
        if hadIcebox {
            notifyIceboxScheduleUpdated()
        }
        scheduleSave()
    }

    /// 批量将指定照片（如系统截图）一键移入待删清单，单次发布 UI 更新零卡顿
    func stageBatchForTrash(orderedIDs: [String], bytesByID: [String: Int64], sourceTag: String) {
        guard !orderedIDs.isEmpty else { return }
        let now = Date()
        var hadAnyIcebox = false
        var newlyReviewed = 0

        for (idx, assetID) in orderedIDs.enumerated() {
            let wasUnreviewed = isUnreviewed(assetID)
            if icebox.removeValue(forKey: assetID) != nil {
                hadAnyIcebox = true
            }
            keptIDs.remove(assetID)
            let est = max(0, bytesByID[assetID] ?? 0)
            stagedTrash[assetID] = StagedTrashEntry(
                assetID: assetID,
                stagedAt: now.addingTimeInterval(Double(-idx) * 0.001),
                estimatedBytes: est,
                sourceTag: sourceTag
            )
            if wasUnreviewed {
                newlyReviewed += 1
            }
        }

        if newlyReviewed > 0 {
            stats.totalReviewedCount += newlyReviewed
        }
        if hadAnyIcebox {
            notifyIceboxScheduleUpdated()
        }
        scheduleSave()
    }

    func freezeInIcebox(_ assetID: String, cooldownHours: Double = 24.0, recordUndo: Bool = true) {
        let prev = currentState(of: assetID)
        let wasUnreviewed = isUnreviewed(assetID)

        keptIDs.remove(assetID)
        stagedTrash.removeValue(forKey: assetID)
        let now = Date()
        icebox[assetID] = IceboxEntry(
            assetID: assetID,
            frozenAt: now,
            unlockAt: now.addingTimeInterval(max(0.1, cooldownHours) * 3600.0)
        )

        if wasUnreviewed {
            stats.totalReviewedCount += 1
        }
        if recordUndo {
            pushUndo(UndoDecisionRecord(assetID: assetID, previousState: prev, didIncrementReviewedCount: wasUnreviewed))
        }
        notifyIceboxScheduleUpdated()
        scheduleSave()
    }

    func updateStagedBytes(for assetID: String, exactBytes: Int64) {
        guard let existing = stagedTrash[assetID], exactBytes > 0, existing.estimatedBytes != exactBytes else { return }
        stagedTrash[assetID] = StagedTrashEntry(
            assetID: existing.assetID,
            stagedAt: existing.stagedAt,
            estimatedBytes: exactBytes,
            sourceTag: existing.sourceTag
        )
        scheduleSave()
    }

    // MARK: - 救回、撤销与维护

    func rescueFromTrash(_ assetID: String, markAsKept: Bool = true) {
        guard stagedTrash.removeValue(forKey: assetID) != nil else { return }
        undoStack.removeAll { $0.assetID == assetID }
        if markAsKept {
            keptIDs.insert(assetID)
        } else {
            stats.totalReviewedCount = max(0, stats.totalReviewedCount - 1)
        }
        scheduleSave()
    }

    func rescueAllFromTrash(markAsKept: Bool) {
        guard !stagedTrash.isEmpty else { return }
        let rescuedSet = Set(stagedTrash.keys)
        stagedTrash.removeAll()
        undoStack.removeAll { rescuedSet.contains($0.assetID) }
        if markAsKept {
            keptIDs.formUnion(rescuedSet)
        } else {
            stats.totalReviewedCount = max(0, stats.totalReviewedCount - rescuedSet.count)
        }
        scheduleSave()
    }

    /// 重置“已审保留”记忆（不触碰系统相册任何照片，供用户希望全量重审时在设置中心调用）
    func resetKeptReviewHistory() {
        guard !keptIDs.isEmpty else { return }
        let clearedCount = keptIDs.count
        keptIDs.removeAll()
        undoStack.removeAll()
        stats.totalReviewedCount = max(0, stats.totalReviewedCount - clearedCount)
        flushToDiskNow()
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
        let hadIcebox = icebox.removeValue(forKey: assetID) != nil
        var addedIcebox = false

        switch state {
        case .unreviewed:
            break
        case .kept:
            keptIDs.insert(assetID)
        case .staged(let entry):
            stagedTrash[assetID] = entry
        case .frozen(let entry):
            icebox[assetID] = entry
            addedIcebox = true
        }

        if decrementReviewed && stats.totalReviewedCount > 0 {
            stats.totalReviewedCount -= 1
        }
        if hadIcebox || addedIcebox {
            notifyIceboxScheduleUpdated()
        }
        scheduleSave()
    }

    // MARK: - 系统删除确认后落账与外部同步

    func confirmSystemDeletionSucceeded(for deletedIDs: [String], fallbackBytesByID: [String: Int64] = [:]) {
        guard !deletedIDs.isEmpty else { return }
        let deletedSet = Set(deletedIDs)
        var freedBytes: Int64 = 0

        for id in deletedSet {
            if let entry = stagedTrash.removeValue(forKey: id) {
                freedBytes += entry.estimatedBytes
            } else if let snapshotBytes = fallbackBytesByID[id] {
                freedBytes += snapshotBytes
            }
            keptIDs.remove(id)
            icebox.removeValue(forKey: id)
        }
        undoStack.removeAll { deletedSet.contains($0.assetID) }
        stats.totalPurgedCount += deletedSet.count
        stats.totalFreedBytes += freedBytes
        notifyIceboxScheduleUpdated()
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

        if icebox.count != beforeIceboxCount {
            notifyIceboxScheduleUpdated()
        }
        if stagedTrash.count != beforeTrashCount
            || icebox.count != beforeIceboxCount
            || keptIDs.count != beforeKeptCount {
            scheduleSave()
        }
    }

    // MARK: - 磁盘持久化

    private func notifyIceboxScheduleUpdated() {
        onEarliestIceboxUnlockChanged?(earliestPendingIceboxUnlockDate)
    }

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
        let primary = storageURL
        let backup = backupURL
        saveTask?.cancel()
        saveTask = Task.detached(priority: .utility) {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            Self.writeSnapshot(snapshot, primaryURL: primary, backupURL: backup)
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
        Self.writeSnapshot(snapshot, primaryURL: storageURL, backupURL: backupURL)
    }

    private func loadFromDisk() {
        let decoder = JSONDecoder()
        if FileManager.default.fileExists(atPath: storageURL.path),
           let data = try? Data(contentsOf: storageURL),
           let decoded = try? decoder.decode(DecisionLedgerSnapshot.self, from: data) {
            applyDecodedSnapshot(decoded)
            return
        }

        // 若主账本损坏，隔离原文件并自动从原子滚动备份自愈恢复，绝不静默丢失用户进度
        if FileManager.default.fileExists(atPath: storageURL.path) {
            let corruptURL = storageURL.deletingLastPathComponent().appendingPathComponent("decision_ledger_v2.corrupt.json")
            try? FileManager.default.removeItem(at: corruptURL)
            try? FileManager.default.moveItem(at: storageURL, to: corruptURL)
        }

        if FileManager.default.fileExists(atPath: backupURL.path),
           let backupData = try? Data(contentsOf: backupURL),
           let recovered = try? decoder.decode(DecisionLedgerSnapshot.self, from: backupData) {
            applyDecodedSnapshot(recovered)
            Self.writeSnapshot(recovered, primaryURL: storageURL, backupURL: backupURL)
        }
    }

    private func applyDecodedSnapshot(_ decoded: DecisionLedgerSnapshot) {
        self.keptIDs = decoded.keptIDs
        self.stagedTrash = decoded.stagedTrash
        self.icebox = decoded.icebox
        self.stats = decoded.stats
    }

    nonisolated private static func writeSnapshot(_ snapshot: DecisionLedgerSnapshot, primaryURL: URL, backupURL: URL) {
        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(snapshot) else { return }
        try? data.write(to: primaryURL, options: [.atomic])
        try? data.write(to: backupURL, options: [.atomic])
    }
}
