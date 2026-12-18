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
        case .allUnreviewed: return "全量时光流"
        case .screenshotsOnly: return "截图逐张审"
        case .videosAndHighMP: return "视频与大图"
        case .livePhotosOnly: return "实况照片流"
        case .randomSprint30: return "30帧随机盲盒"
        }
    }

    var subtitle: String {
        switch self {
        case .allUnreviewed: return "按时间倒序逐帧自主去留"
        case .screenshotsOnly: return "高频临时截图，逐张过目防误删"
        case .videosAndHighMP: return "优先攻克高占用视频与高像素照片"
        case .livePhotosOnly: return "长按或点按检视动态瞬间与声音"
        case .randomSprint30: return "随机抽取 30 张无压力微冲刺"
        }
    }

    var iconName: String {
        switch self {
        case .allUnreviewed: return "sparkles.rectangle.stack.fill"
        case .screenshotsOnly: return "viewfinder.rectangular"
        case .videosAndHighMP: return "externaldrive.fill.badge.timemachine"
        case .livePhotosOnly: return "livephoto.play"
        case .randomSprint30: return "dice.fill"
        }
    }

    var accentColor: Color {
        switch self {
        case .allUnreviewed: return Color(red: 0.18, green: 0.90, blue: 0.62)
        case .screenshotsOnly: return Color(red: 0.35, green: 0.78, blue: 0.98)
        case .videosAndHighMP: return Color(red: 1.00, green: 0.56, blue: 0.32)
        case .livePhotosOnly: return Color(red: 1.00, green: 0.82, blue: 0.40)
        case .randomSprint30: return Color(red: 0.75, green: 0.52, blue: 1.00)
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
