import Foundation
import CoreGraphics

/// 媒体细分形态（纯值类型，跨线程安全）
enum MediaKind: String, Codable, Hashable, Sendable {
    case photo
    case livePhoto
    case screenshot
    case video

    var badgeTitle: String {
        switch self {
        case .photo: return "照片"
        case .livePhoto: return "实况"
        case .screenshot: return "截图"
        case .video: return "视频"
        }
    }

    var systemIcon: String {
        switch self {
        case .photo: return "photo"
        case .livePhoto: return "livephoto"
        case .screenshot: return "rectangle.dashed"
        case .video: return "video.fill"
        }
    }
}

/// 轻量级相册资产存根：启动时毫秒级构建，不持有大图或阻塞 I/O
struct AssetStub: Identifiable, Hashable, Sendable {
    let id: String
    let creationDate: Date
    let year: Int
    let month: Int
    let yearMonthKey: String
    let mediaKind: MediaKind
    let pixelWidth: Int
    let pixelHeight: Int
    let duration: TimeInterval
    let isFavorite: Bool
    let isHDR: Bool

    var megapixels: Double {
        Double(Int64(pixelWidth) * Int64(pixelHeight)) / 1_000_000.0
    }

    var resolutionBadge: String {
        if mediaKind == .video {
            if max(pixelWidth, pixelHeight) >= 3840 { return "4K" }
            if max(pixelWidth, pixelHeight) >= 1920 { return "1080P" }
            return "\(pixelWidth)×\(pixelHeight)"
        }
        return String(format: "%.1f MP", megapixels)
    }

    var isHighPixelOrVideo: Bool {
        mediaKind == .video || megapixels >= 20.0
    }

    var durationBadge: String? {
        guard mediaKind == .video, duration > 0 else { return nil }
        let totalSeconds = Int(duration.rounded())
        return String(format: "%d:%02d", totalSeconds / 60, totalSeconds % 60)
    }

    func withFavorite(_ newValue: Bool) -> AssetStub {
        AssetStub(
            id: id,
            creationDate: creationDate,
            year: year,
            month: month,
            yearMonthKey: yearMonthKey,
            mediaKind: mediaKind,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            duration: duration,
            isFavorite: newValue,
            isHDR: isHDR
        )
    }

    fileprivate static let formatterLock = NSLock()
    private static let displayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    fileprivate static let clusterTitleFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM月dd日 HH:mm"
        return formatter
    }()

    var formattedCreationDate: String {
        Self.formatterLock.lock()
        defer { Self.formatterLock.unlock() }
        return Self.displayFormatter.string(from: creationDate)
    }
}

/// 同刻连拍簇：仅用于触发人工同步缩放比选，绝不用于自动批量删除
struct MomentCluster: Identifiable, Hashable, Sendable {
    let id: String
    let assets: [AssetStub]
    let startDate: Date

    var count: Int { assets.count }

    var titleText: String {
        AssetStub.formatterLock.lock()
        let timeStr = AssetStub.clusterTitleFormatter.string(from: startDate)
        AssetStub.formatterLock.unlock()
        return "\(timeStr) · 同刻 \(assets.count) 张"
    }
}

/// 端侧焦点与体积透视报告（仅辅助肉眼判断）
struct AssetXRayReport: Equatable, Sendable {
    let assetID: String
    let fileSizeBytes: Int64
    let sharpnessScore: Int
    let formatBadge: String

    var isHeavyFile: Bool {
        fileSizeBytes >= 10 * 1024 * 1024
    }

    var formattedSize: String {
        ByteFormatterUtil.format(bytes: fileSizeBytes)
    }

    var sharpnessHint: String {
        if sharpnessScore >= 72 {
            return "清晰锐利 (\(sharpnessScore))"
        } else if sharpnessScore >= 42 {
            return "清晰正常 (\(sharpnessScore))"
        } else {
            return "柔和/微虚 (\(sharpnessScore))"
        }
    }
}

enum ByteFormatterUtil {
    static func format(bytes: Int64) -> String {
        guard bytes > 0 else { return "0 KB" }
        let mb = Double(bytes) / (1024.0 * 1024.0)
        if mb >= 1024.0 {
            return String(format: "%.2f GB", mb / 1024.0)
        } else if mb >= 1.0 {
            return String(format: "%.1f MB", mb)
        } else {
            return "\(max(1, Int(Double(bytes) / 1024.0))) KB"
        }
    }
}
