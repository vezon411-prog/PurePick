import Foundation

/// 犹豫冰盒条目：下滑冰封纠结照片，默认冷却 24 小时后复审
struct IceboxEntry: Codable, Identifiable, Equatable, Sendable {
    var id: String { assetID }
    let assetID: String
    let frozenAt: Date
    let unlockAt: Date

    func isUnlocked(at now: Date = Date()) -> Bool {
        now >= unlockAt
    }

    func remainingText(at now: Date = Date()) -> String {
        let remaining = unlockAt.timeIntervalSince(now)
        if remaining <= 0 {
            return "已冷却 · 可复审"
        }
        let hours = Int(remaining) / 3600
        let minutes = (Int(remaining) % 3600) / 60
        if hours > 0 {
            return "冷却剩余 \(hours)h \(minutes)m"
        }
        return "冷却剩余 \(max(1, minutes))m"
    }
}

/// 暂存保险箱条目：用户亲手裁决淘汰的照片，需经二次核验后才移交系统“最近删除”
struct StagedTrashEntry: Codable, Identifiable, Equatable, Sendable {
    var id: String { assetID }
    let assetID: String
    let stagedAt: Date
    let estimatedBytes: Int64
    let sourceTag: String
}

/// 累计清理战果统计
struct LifetimeCleanupStats: Codable, Equatable, Sendable {
    var totalReviewedCount: Int = 0
    var totalPurgedCount: Int = 0
    var totalFreedBytes: Int64 = 0
    var completedSprintsCount: Int = 0
}

/// 持久化账本快照
struct DecisionLedgerSnapshot: Codable, Sendable {
    var schemaVersion: Int = 2
    var keptIDs: Set<String> = []
    var stagedTrash: [String: StagedTrashEntry] = [:]
    var icebox: [String: IceboxEntry] = [:]
    var stats: LifetimeCleanupStats = LifetimeCleanupStats()
}

/// 单步撤销状态快照
enum PreviousDecisionState: Sendable {
    case unreviewed
    case kept
    case staged(StagedTrashEntry)
    case frozen(IceboxEntry)
}

struct UndoDecisionRecord: Sendable {
    let assetID: String
    let previousState: PreviousDecisionState
    let didIncrementReviewedCount: Bool
}
