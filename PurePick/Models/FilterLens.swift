import SwiftUI

/// 自主精筛透镜：仅筛选待审阅流，绝不进行任何自动预勾选批量删除
enum FilterLens: String, CaseIterable, Identifiable, Sendable {
    case allUnreviewed
    case screenshotsOnly
    case videosAndHighMP
    case livePhotosOnly
    case randomSprint30

    var id: String { rawValue }

    var title: String {
        switch self {
        case .allUnreviewed: return "全量待审"
        case .screenshotsOnly: return "截图专审"
        case .videosAndHighMP: return "视频与大图"
        case .livePhotosOnly: return "实况照片"
        case .randomSprint30: return "随机 30 张"
        }
    }

    var subtitle: String {
        switch self {
        case .allUnreviewed: return "按时间从新到旧逐张过目"
        case .screenshotsOnly: return "集中清理临时截图防误删"
        case .videosAndHighMP: return "优先腾出大体积媒体空间"
        case .livePhotosOnly: return "点按检视动态画面与声音"
        case .randomSprint30: return "无压力碎片化随手清一组"
        }
    }

    var iconName: String {
        switch self {
        case .allUnreviewed: return "rectangle.stack"
        case .screenshotsOnly: return "viewfinder.rectangular"
        case .videosAndHighMP: return "arrow.up.right.video"
        case .livePhotosOnly: return "livephoto"
        case .randomSprint30: return "sparkles"
        }
    }

    var accentColor: Color {
        switch self {
        case .allUnreviewed: return PPTheme.iceSilver
        case .screenshotsOnly: return PPTheme.frostBlue
        case .videosAndHighMP: return Color(red: 0.68, green: 0.78, blue: 0.90)
        case .livePhotosOnly: return PPTheme.keepMint
        case .randomSprint30: return Color(red: 0.75, green: 0.80, blue: 0.94)
        }
    }
}

/// 年月时光切片（避免一次性面对数千张总数带来的心理压力）
struct MonthSlice: Identifiable, Hashable, Sendable {
    let id: String // "2026-12"
    let year: Int
    let month: Int
    let assetIDs: [String]

    var displayTitle: String {
        "\(year)年 \(month)月"
    }

    var totalCount: Int {
        assetIDs.count
    }
}
