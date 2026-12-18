import Foundation
import Photos
import UIKit
import CoreGraphics

/// 端侧离线焦点与文件体积透视分析器（Actor 隔离，LRU 缓存，零网络请求）
actor AssetXRayAnalyzer {
    static let shared = AssetXRayAnalyzer()

    private var cache: [String: AssetXRayReport] = [:]
    private var accessOrder: [String] = []
    private let maxCacheEntries = 400

    func cachedReport(for assetID: String) -> AssetXRayReport? {
        cache[assetID]
    }

    func analyze(asset: PHAsset) async -> AssetXRayReport {
        let id = asset.localIdentifier
        if let hit = cache[id] {
            return hit
        }

        let (fileSize, formatBadge) = Self.extractResourceMetrics(for: asset)
        let sharpness: Int
        if asset.mediaType == .video {
            sharpness = 80
        } else {
            let sampleImage = await Self.requestFastAnalysisThumbnail(for: asset)
            sharpness = Self.computeCenterWeightedSobelSharpness(from: sampleImage)
        }

        let report = AssetXRayReport(
            assetID: id,
            fileSizeBytes: fileSize,
            sharpnessScore: sharpness,
            formatBadge: formatBadge
        )
        storeInCache(report)
        return report
    }

    /// 仅快速读取字节体积（供滑入暂存箱时即时计算释放空间）
    nonisolated static func quickEstimatedBytes(for asset: PHAsset) -> Int64 {
        extractResourceMetrics(for: asset).0
    }

    private func storeInCache(_ report: AssetXRayReport) {
        let id = report.assetID
        cache[id] = report
        accessOrder.removeAll { $0 == id }
        accessOrder.append(id)
        if accessOrder.count > maxCacheEntries, let oldest = accessOrder.first {
            accessOrder.removeFirst()
            cache.removeValue(forKey: oldest)
        }
    }

    // MARK: - 安全提取 PHAssetResource 字节大小与编码格式

    nonisolated private static func extractResourceMetrics(for asset: PHAsset) -> (Int64, String) {
        let resources = PHAssetResource.assetResources(for: asset)
        let preferredTypes: [PHAssetResourceType] = [
            .fullSizePhoto, .photo, .fullSizeVideo, .video, .alternatePhoto
        ]
        let chosen = preferredTypes.compactMap { targetType in
            resources.first(where: { $0.type == targetType })
        }.first ?? resources.first

        var totalBytes: Int64 = 0
        let fileSizeSelector = NSSelectorFromString("fileSize")
        for res in resources {
            // 仅累加主文件与配套实况视频体积，先检查 responds(to:) 杜绝 ObjC KVC 异常
            if res.type == .photo || res.type == .fullSizePhoto || res.type == .video || res.type == .fullSizeVideo || res.type == .pairedVideo {
                if res.responds(to: fileSizeSelector),
                   let value = res.value(forKey: "fileSize") as? NSNumber {
                    totalBytes += value.int64Value
                }
            }
        }

        if totalBytes <= 0 {
            // 兜底像素面积估算（iCloud 未同步元数据极端场景）
            let pixels = Int64(max(1, asset.pixelWidth) * max(1, asset.pixelHeight))
            totalBytes = asset.mediaType == .video ? max(3_500_000, Int64(asset.duration * 1_800_000)) : (pixels / 4)
        }

        let ext = (chosen?.originalFilename as NSString?)?.pathExtension.uppercased() ?? ""
        let badge: String
        if ext == "DNG" || ext == "RAW" {
            badge = "ProRAW"
        } else if !ext.isEmpty {
            badge = ext
        } else {
            badge = asset.mediaType == .video ? "MOV" : "HEIC"
        }

        return (totalBytes, badge)
    }

    // MARK: - 快速请求 240px 端侧灰度采样缩略图（加锁防重入 + 全分支兜底防 Actor 死锁）

    nonisolated private static func requestFastAnalysisThumbnail(for asset: PHAsset) async -> CGImage? {
        await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .fastFormat
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = false
            options.isSynchronous = false

            let lock = NSLock()
            var hasResumed = false

            func safeResume(_ result: CGImage?) {
                lock.lock()
                let shouldResume = !hasResumed
                hasResumed = true
                lock.unlock()
                if shouldResume {
                    continuation.resume(returning: result)
                }
            }

            PHImageManager.default().requestImage(
                for: asset,
                targetSize: CGSize(width: 240, height: 240),
                contentMode: .aspectFit,
                options: options
            ) { image, _ in
                if let cgImage = image?.cgImage {
                    safeResume(cgImage)
                } else if let uiImage = image {
                    // 兼容 CIImage / IOSurface 后端 UIImage 转 CGImage
                    let format = UIGraphicsImageRendererFormat()
                    format.scale = 1.0
                    let rendered = UIGraphicsImageRenderer(size: uiImage.size, format: format).image { _ in
                        uiImage.draw(in: CGRect(origin: .zero, size: uiImage.size))
                    }
                    safeResume(rendered.cgImage)
                } else {
                    // iCloud 仅云端资产在禁网快速采样下可能直接返回 nil，必须立即恢复避免 Actor 永久挂起
                    safeResume(nil)
                }
            }
        }
    }

    // MARK: - 中心加权 Sobel 边缘梯度清晰度评分 (0...100)

    nonisolated private static func computeCenterWeightedSobelSharpness(from cgImage: CGImage?) -> Int {
        guard let cgImage else { return 60 }
        let width = min(200, cgImage.width)
        let height = min(200, cgImage.height)
        guard width >= 24, height >= 24 else { return 60 }

        var pixels = [UInt8](repeating: 0, count: width * height)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return 60
        }
        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        // 取中心 70% 核心对焦区域做 Sobel 梯度能量统计，排除纯色天空/背景虚化干扰
        let xStart = max(1, Int(Double(width) * 0.15))
        let xEnd = min(width - 2, Int(Double(width) * 0.85))
        let yStart = max(1, Int(Double(height) * 0.15))
        let yEnd = min(height - 2, Int(Double(height) * 0.85))
        guard xEnd > xStart, yEnd > yStart else { return 60 }

        var gradientSum: Double = 0
        var strongEdgeCount: Int = 0
        var sampleCount: Int = 0

        for y in yStart...yEnd {
            let rowAbove = (y - 1) * width
            let rowCurr = y * width
            let rowBelow = (y + 1) * width
            for x in xStart...xEnd {
                let tl = Int(pixels[rowAbove + x - 1])
                let tc = Int(pixels[rowAbove + x])
                let tr = Int(pixels[rowAbove + x + 1])
                let ml = Int(pixels[rowCurr + x - 1])
                let mr = Int(pixels[rowCurr + x + 1])
                let bl = Int(pixels[rowBelow + x - 1])
                let bc = Int(pixels[rowBelow + x])
                let br = Int(pixels[rowBelow + x + 1])

                let gx = -tl + tr - 2 * ml + 2 * mr - bl + br
                let gy = -tl - 2 * tc - tr + bl + 2 * bc + br
                let mag = sqrt(Double(gx * gx + gy * gy))
                gradientSum += mag
                if mag > 95.0 {
                    strongEdgeCount += 1
                }
                sampleCount += 1
            }
        }

        guard sampleCount > 0 else { return 60 }
        let meanGrad = gradientSum / Double(sampleCount)
        let strongRatio = Double(strongEdgeCount) / Double(sampleCount)
        let rawScore = (meanGrad * 1.15) + (strongRatio * 185.0)
        return max(12, min(99, Int(rawScore.rounded())))
    }
}
