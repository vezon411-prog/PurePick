import Foundation

/// 犹豫冰盒条目：下滑冰封纠结照片，默认冷却 24 小时后复审（具备跨版本字段缺失容错解码）
struct IceboxEntry: Codable, Identifiable, Equatable, Sendable {
    var id: String { assetID }
    let assetID: String
    let frozenAt: Date
    let unlockAt: Date

    init(assetID: String, frozenAt: Date, unlockAt: Date) {
        self.assetID = assetID
        self.frozenAt = frozenAt
        self.unlockAt = unlockAt
    }

    private enum CodingKeys: String, CodingKey {
        case assetID, frozenAt, unlockAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.assetID = try c.decode(String.self, forKey: .assetID)
        let frozen = try c.decodeIfPresent(Date.self, forKey: .frozenAt) ?? Date()
        self.frozenAt = frozen
        self.unlockAt = try c.decodeIfPresent(Date.self, forKey: .unlockAt) ?? frozen.addingTimeInterval(24 * 3600)
    }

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

    init(assetID: String, stagedAt: Date, estimatedBytes: Int64, sourceTag: String) {
        self.assetID = assetID
        self.stagedAt = stagedAt
        self.estimatedBytes = estimatedBytes
        self.sourceTag = sourceTag
    }

    private enum CodingKeys: String, CodingKey {
        case assetID, stagedAt, estimatedBytes, sourceTag
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.assetID = try c.decode(String.self, forKey: .assetID)
        self.stagedAt = try c.decodeIfPresent(Date.self, forKey: .stagedAt) ?? Date()
        self.estimatedBytes = max(0, try c.decodeIfPresent(Int64.self, forKey: .estimatedBytes) ?? 0)
        self.sourceTag = try c.decodeIfPresent(String.self, forKey: .sourceTag) ?? "单张自主左滑"
    }
}

/// 累计清理战果统计（支持前后向平滑演进，新增统计维度绝不破坏旧版存档）
struct LifetimeCleanupStats: Codable, Equatable, Sendable {
    var totalReviewedCount: Int = 0
    var totalPurgedCount: Int = 0
    var totalFreedBytes: Int64 = 0
    var completedSprintsCount: Int = 0

    init(
        totalReviewedCount: Int = 0,
        totalPurgedCount: Int = 0,
        totalFreedBytes: Int64 = 0,
        completedSprintsCount: Int = 0
    ) {
        self.totalReviewedCount = totalReviewedCount
        self.totalPurgedCount = totalPurgedCount
        self.totalFreedBytes = totalFreedBytes
        self.completedSprintsCount = completedSprintsCount
    }

    private enum CodingKeys: String, CodingKey {
        case totalReviewedCount, totalPurgedCount, totalFreedBytes, completedSprintsCount
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.totalReviewedCount = max(0, try c.decodeIfPresent(Int.self, forKey: .totalReviewedCount) ?? 0)
        self.totalPurgedCount = max(0, try c.decodeIfPresent(Int.self, forKey: .totalPurgedCount) ?? 0)
        self.totalFreedBytes = max(0, try c.decodeIfPresent(Int64.self, forKey: .totalFreedBytes) ?? 0)
        self.completedSprintsCount = max(0, try c.decodeIfPresent(Int.self, forKey: .completedSprintsCount) ?? 0)
    }
}

/// 持久化账本快照（显式 decodeIfPresent 容错解码：未来 v1.2/v2.0 任意扩展字段均 100% 无损升级）
struct DecisionLedgerSnapshot: Codable, Sendable {
    static let currentSchemaVersion: Int = 2

    var schemaVersion: Int = Self.currentSchemaVersion
    var keptIDs: Set<String> = []
    var stagedTrash: [String: StagedTrashEntry] = [:]
    var icebox: [String: IceboxEntry] = [:]
    var stats: LifetimeCleanupStats = LifetimeCleanupStats()

    init(
        schemaVersion: Int = Self.currentSchemaVersion,
        keptIDs: Set<String> = [],
        stagedTrash: [String: StagedTrashEntry] = [:],
        icebox: [String: IceboxEntry] = [:],
        stats: LifetimeCleanupStats = LifetimeCleanupStats()
    ) {
        self.schemaVersion = schemaVersion
        self.keptIDs = keptIDs
        self.stagedTrash = stagedTrash
        self.icebox = icebox
        self.stats = stats
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, keptIDs, stagedTrash, icebox, stats
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Self.currentSchemaVersion
        self.keptIDs = try c.decodeIfPresent(Set<String>.self, forKey: .keptIDs) ?? []
        self.stagedTrash = try c.decodeIfPresent([String: StagedTrashEntry].self, forKey: .stagedTrash) ?? [:]
        self.icebox = try c.decodeIfPresent([String: IceboxEntry].self, forKey: .icebox) ?? [:]
        self.stats = try c.decodeIfPresent(LifetimeCleanupStats.self, forKey: .stats) ?? LifetimeCleanupStats()
    }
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
