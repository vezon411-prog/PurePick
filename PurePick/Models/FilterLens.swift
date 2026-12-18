import SwiftUI
import UIKit

/// 按照片类型分类筛选：仅帮你挑出对应类型的照片，绝不自动批量误删
enum FilterLens: String, CaseIterable, Identifiable, Sendable {
    case allUnreviewed
    case screenshotsOnly
    case videosAndHighMP
    case livePhotosOnly
    case randomSprint30

    var id: String { rawValue }

    var title: String {
        switch self {
        case .allUnreviewed: return "全部未整理"
        case .screenshotsOnly: return "手机截图"
        case .videosAndHighMP: return "视频与大图"
        case .livePhotosOnly: return "实况照片"
        case .randomSprint30: return "随机挑 30 张"
        }
    }

    var subtitle: String {
        switch self {
        case .allUnreviewed: return "按拍摄时间一张张挑选"
        case .screenshotsOnly: return "集中清理临时截图防漏删"
        case .videosAndHighMP: return "优先清理最占空间的大文件"
        case .livePhotosOnly: return "点按播放动态画面与声音"
        case .randomSprint30: return "碎片时间随手轻松整理一组"
        }
    }

    var iconName: String {
        switch self {
        case .allUnreviewed: return "photo.on.rectangle.angled"
        case .screenshotsOnly: return "rectangle.inset.filled.and.person.filled"
        case .videosAndHighMP: return "video.badge.waveform"
        case .livePhotosOnly: return "livephoto"
        case .randomSprint30: return "sparkles"
        }
    }

    var accentColor: Color {
        switch self {
        case .allUnreviewed: return PPTheme.accentBlue
        case .screenshotsOnly: return Color(uiColor: .systemIndigo)
        case .videosAndHighMP: return PPTheme.warmOrange
        case .livePhotosOnly: return PPTheme.keepGreen
        case .randomSprint30: return Color(uiColor: .systemTeal)
        }
    }
}

/// 按月份分组（化整为零，不用一次面对几千张照片有压力）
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
