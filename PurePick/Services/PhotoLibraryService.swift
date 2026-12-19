import Foundation
import Combine
import Photos
import PhotosUI
import UIKit
import AVFoundation

/// PhotoKit 高性能资产服务：严格遵循“先获授权、后建缓存管理器”生命周期，杜绝冷启动 XPC 抢占
@MainActor
final class PhotoLibraryService: NSObject, ObservableObject {
    @Published private(set) var authorizationStatus: PHAuthorizationStatus
    @Published private(set) var isRequestingAuthorization: Bool = false
    @Published var authorizationDiagnosticMessage: String? = nil

    @Published private(set) var allStubs: [AssetStub] = []
    @Published private(set) var stubsByID: [String: AssetStub] = [:]
    @Published private(set) var monthSlices: [MonthSlice] = []
    @Published private(set) var momentClusters: [MomentCluster] = []
    @Published private(set) var clusterByAssetID: [String: MomentCluster] = [:]
    @Published private(set) var cleanableScreenshots: [AssetStub] = []
    @Published private(set) var favoritedScreenshotsCount: Int = 0
    @Published private(set) var isIndexing: Bool = false

    /// 懒加载：必须在获得 .authorized 或 .limited 权限后才可创建，严禁在 .notDetermined 阶段实例化
    private var cachingManager: PHCachingImageManager? = nil
    private var assetsByID: [String: PHAsset] = [:]
    private var currentlyCachedIDs: Set<String> = []
    /// 内存级 GPU 预解压图像环形缓冲区（当前帧 -1 ... +6），实现 120Hz 零等待、零菊花切卡
    private var predecodedImages: [String: UIImage] = [:]
    /// 32x32 离线预烘焙暗调柔焦氛围底图（替代实时 .blur(radius:24)，旋转拖拽 0 GPU 离屏渲染开销！）
    private var prebakedAmbientBackdrops: [String: UIImage] = [:]
    private var predecodedFullQualityIDs: Set<String> = []
    private var inFlightPredecodeRequests: [String: PHImageRequestID] = [:]
    private var reloadDebounceTask: Task<Void, Never>?
    private var isRegisteredObserver: Bool = false

    var onLibraryValidIDsChanged: ((Set<String>) -> Void)?

    override init() {
        self.authorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        super.init()
        if hasReadAccess {
            _ = obtainCachingManager()
            registerObserverIfAuthorized()
        }
    }

    deinit {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .authorized || status == .limited {
            PHPhotoLibrary.shared().unregisterChangeObserver(self)
        }
    }

    var hasReadAccess: Bool {
        authorizationStatus == .authorized || authorizationStatus == .limited
    }

    var isLimitedAccess: Bool {
        authorizationStatus == .limited
    }

    var permissionStatusTitle: String {
        switch authorizationStatus {
        case .authorized: return "完全访问"
        case .limited: return "部分照片访问"
        case .denied: return "已关闭"
        case .restricted: return "系统受限"
        case .notDetermined: return "待授权"
        @unknown default: return "未知状态"
        }
    }

    private func obtainCachingManager() -> PHCachingImageManager {
        if let existing = cachingManager {
            return existing
        }
        let manager = PHCachingImageManager()
        manager.allowsCachingHighQualityImages = true
        self.cachingManager = manager
        return manager
    }

    private func registerObserverIfAuthorized() {
        guard hasReadAccess, !isRegisteredObserver else { return }
        isRegisteredObserver = true
        PHPhotoLibrary.shared().register(self)
    }

    // MARK: - 权限申请（主线程回调 + 系统弹窗状态看门狗 + 诊断兜底）

    func requestAuthorization() async {
        guard !isRequestingAuthorization else { return }
        HapticEngine.shared.thresholdTick()

        let preCheck = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        self.authorizationStatus = preCheck

        if preCheck == .authorized || preCheck == .limited {
            authorizationDiagnosticMessage = nil
            _ = obtainCachingManager()
            registerObserverIfAuthorized()
            await reloadLibraryIndex()
            return
        }

        if preCheck == .denied || preCheck == .restricted {
            authorizationDiagnosticMessage = "当前相册权限处于关闭或受限状态，请点击下方按钮打开 iPhone 系统设置，将【照片】设为“完全访问”。"
            return
        }

        isRequestingAuthorization = true
        authorizationDiagnosticMessage = nil
        NSLog("[PUREPICK_AUTH] Starting PHPhotoLibrary.requestAuthorization(.readWrite), preCheck=\(preCheck.rawValue)")

        let callbackStatus: PHAuthorizationStatus = await withCheckedContinuation { continuation in
            let lock = NSLock()
            var didResume = false

            func safeResume(_ status: PHAuthorizationStatus, source: String) {
                lock.lock()
                let shouldResume = !didResume
                didResume = true
                lock.unlock()
                if shouldResume {
                    NSLog("[PUREPICK_AUTH] Resumed authorization with status=\(status.rawValue) via \(source)")
                    continuation.resume(returning: status)
                }
            }

            PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
                NSLog("[PUREPICK_AUTH] Native PHPhotoLibrary callback fired with status=\(status.rawValue)")
                DispatchQueue.main.async {
                    safeResume(status, source: "native_callback")
                }
            }

            // 25 秒兜底保护：绝不在用户阅读系统弹窗期间提前抢断，仅防极端系统服务卡死
            DispatchQueue.main.asyncAfter(deadline: .now() + 25.0) {
                safeResume(PHPhotoLibrary.authorizationStatus(for: .readWrite), source: "watchdog_25s")
            }
        }

        let verifiedStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        let finalStatus = (callbackStatus != .notDetermined) ? callbackStatus : verifiedStatus

        self.authorizationStatus = finalStatus
        self.isRequestingAuthorization = false

        if hasReadAccess {
            authorizationDiagnosticMessage = nil
            HapticEngine.shared.keepConfirmed()
            _ = obtainCachingManager()
            registerObserverIfAuthorized()
            await reloadLibraryIndex()
        } else if finalStatus == .denied || finalStatus == .restricted {
            HapticEngine.shared.trashStaged()
            authorizationDiagnosticMessage = "未授予相册访问权限。请点击下方“打开 iPhone 系统设置”，在【照片】中选择“完全访问”。"
        } else {
            HapticEngine.shared.trashStaged()
            authorizationDiagnosticMessage = "系统未弹出授权窗口（可能受“屏幕使用时间 -> 内容和隐私访问限制 -> 照片”锁定影响）。请点击下方“打开 iPhone 系统设置”检查并开启照片权限。"
        }
    }

    /// 从系统设置切回前台时自动刷新相册授权状态；若权限被收回则立即清空内存缓存
    func refreshAuthorizationOnForeground() async {
        let latest = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        let previous = self.authorizationStatus
        self.authorizationStatus = latest
        if hasReadAccess {
            authorizationDiagnosticMessage = nil
            _ = obtainCachingManager()
            registerObserverIfAuthorized()
            if previous != latest || allStubs.isEmpty {
                await reloadLibraryIndex()
            }
        } else if !allStubs.isEmpty || !assetsByID.isEmpty || cachingManager != nil {
            cachingManager?.stopCachingImagesForAllAssets()
            cachingManager = nil
            currentlyCachedIDs.removeAll()
            predecodedImages.removeAll()
            prebakedAmbientBackdrops.removeAll()
            predecodedFullQualityIDs.removeAll()
            inFlightPredecodeRequests.removeAll()
            assetsByID.removeAll()
            allStubs.removeAll()
            stubsByID.removeAll()
            monthSlices.removeAll()
            momentClusters.removeAll()
            clusterByAssetID.removeAll()
            cleanableScreenshots.removeAll()
            favoritedScreenshotsCount = 0
        }
    }

    func presentLimitedLibraryPicker() {
        guard hasReadAccess,
              let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }),
              let rootVC = (scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first)?.rootViewController else {
            return
        }
        var topVC = rootVC
        while let presented = topVC.presentedViewController {
            topVC = presented
        }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: topVC)
    }

    // MARK: - 后台轻量级相册索引与同刻连拍簇检测

    func reloadLibraryIndex() async {
        guard hasReadAccess, !isIndexing else { return }
        _ = obtainCachingManager()
        isIndexing = true
        defer { isIndexing = false }

        let indexed = await Task.detached(priority: .userInitiated) { () -> IndexedLibraryPayload in
            let fetchOptions = PHFetchOptions()
            fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            fetchOptions.includeHiddenAssets = false
            fetchOptions.includeAssetSourceTypes = [.typeUserLibrary, .typeCloudShared, .typeiTunesSynced]

            // 同步读取 iOS 系统“截屏”智能相册，确保 100% 识别所有系统截图
            var screenshotAlbumIDs = Set<String>()
            let screenshotCollections = PHAssetCollection.fetchAssetCollections(
                with: .smartAlbum,
                subtype: .smartAlbumScreenshots,
                options: nil
            )
            screenshotCollections.enumerateObjects { collection, _, _ in
                let shots = PHAsset.fetchAssets(in: collection, options: nil)
                shots.enumerateObjects { shotAsset, _, _ in
                    screenshotAlbumIDs.insert(shotAsset.localIdentifier)
                }
            }

            let result = PHAsset.fetchAssets(with: fetchOptions)
            var stubs: [AssetStub] = []
            stubs.reserveCapacity(result.count)
            var assetDict: [String: PHAsset] = [:]
            assetDict.reserveCapacity(result.count)
            var monthBuckets: [String: (year: Int, month: Int, ids: [String])] = [:]

            let calendar = Calendar(identifier: .gregorian)

            result.enumerateObjects { asset, _, _ in
                guard asset.mediaType == .image || asset.mediaType == .video else { return }
                let id = asset.localIdentifier
                let date = asset.creationDate ?? Date.distantPast
                let comps = calendar.dateComponents([.year, .month], from: date)
                let year = comps.year ?? 1970
                let month = comps.month ?? 1
                let ymKey = String(format: "%04d-%02d", year, month)

                let kind: MediaKind
                if asset.mediaType == .video {
                    kind = .video
                } else if asset.mediaSubtypes.contains(.photoScreenshot) || screenshotAlbumIDs.contains(id) {
                    kind = .screenshot
                } else if asset.mediaSubtypes.contains(.photoLive) {
                    kind = .livePhoto
                } else {
                    kind = .photo
                }

                let stub = AssetStub(
                    id: id,
                    creationDate: date,
                    year: year,
                    month: month,
                    yearMonthKey: ymKey,
                    mediaKind: kind,
                    pixelWidth: asset.pixelWidth,
                    pixelHeight: asset.pixelHeight,
                    duration: asset.duration,
                    isFavorite: asset.isFavorite,
                    isHDR: asset.mediaSubtypes.contains(.photoHDR)
                )

                stubs.append(stub)
                assetDict[id] = asset

                if var existing = monthBuckets[ymKey] {
                    existing.ids.append(id)
                    monthBuckets[ymKey] = existing
                } else {
                    monthBuckets[ymKey] = (year: year, month: month, ids: [id])
                }
            }

            let slices = monthBuckets
                .map { key, val in
                    MonthSlice(id: key, year: val.year, month: val.month, assetIDs: val.ids)
                }
                .sorted { $0.id > $1.id }

            let clusters = Self.buildMomentClusters(from: stubs)
            var clusterMap: [String: MomentCluster] = [:]
            for cluster in clusters {
                for item in cluster.assets {
                    clusterMap[item.id] = cluster
                }
            }

            return IndexedLibraryPayload(
                stubs: stubs,
                assetsByID: assetDict,
                slices: slices,
                clusters: clusters,
                clusterMap: clusterMap
            )
        }.value

        self.allStubs = indexed.stubs
        self.assetsByID = indexed.assetsByID
        self.stubsByID = Dictionary(uniqueKeysWithValues: indexed.stubs.map { ($0.id, $0) })
        self.monthSlices = indexed.slices
        self.momentClusters = indexed.clusters
        self.clusterByAssetID = indexed.clusterMap
        self.rebuildScreenshotCaches()

        let validSet = Set(indexed.assetsByID.keys)
        onLibraryValidIDsChanged?(validSet)
    }

    nonisolated private static func buildMomentClusters(from sortedStubs: [AssetStub]) -> [MomentCluster] {
        var clusters: [MomentCluster] = []
        var buffer: [AssetStub] = []
        let maxGapSeconds: TimeInterval = 22.0
        let maxClusterSize = 10

        func flushBuffer() {
            if buffer.count >= 2 {
                let chronological = buffer.reversed()
                let items = Array(chronological)
                if let first = items.first {
                    clusters.append(MomentCluster(id: first.id, assets: items, startDate: first.creationDate))
                }
            }
            buffer.removeAll(keepingCapacity: true)
        }

        for stub in sortedStubs {
            guard stub.mediaKind == .photo || stub.mediaKind == .livePhoto else {
                flushBuffer()
                continue
            }

            if let prev = buffer.last {
                let gap = abs(prev.creationDate.timeIntervalSince(stub.creationDate))
                if gap <= maxGapSeconds && buffer.count < maxClusterSize {
                    buffer.append(stub)
                } else {
                    flushBuffer()
                    buffer.append(stub)
                }
            } else {
                buffer.append(stub)
            }
        }
        flushBuffer()
        return clusters
    }

    func asset(for id: String) -> PHAsset? {
        assetsByID[id]
    }

    // MARK: - 系统截图快速查询与零卡顿体积估算

    private func rebuildScreenshotCaches() {
        var cleanable: [AssetStub] = []
        var favShots = 0
        for stub in allStubs where stub.mediaKind == .screenshot {
            if stub.isFavorite {
                favShots += 1
            } else {
                cleanable.append(stub)
            }
        }
        self.cleanableScreenshots = cleanable
        self.favoritedScreenshotsCount = favShots
    }

    func systemScreenshotStubs(excludeFavorites: Bool = true) -> [AssetStub] {
        if excludeFavorites {
            return cleanableScreenshots
        }
        return allStubs.filter { $0.mediaKind == .screenshot }
    }

    nonisolated static func fastEstimatedBytes(for stubs: [AssetStub]) -> Int64 {
        stubs.reduce(Int64(0)) { partial, stub in
            let pxBytes = max(180_000, (Int64(max(1, stub.pixelWidth)) * Int64(max(1, stub.pixelHeight))) / 3)
            return partial + pxBytes
        }
    }

    func computeExactBytesByID(for assetIDs: [String]) async -> [String: Int64] {
        let matchedAssets: [(String, PHAsset)] = assetIDs.compactMap { id in
            guard let a = assetsByID[id] else { return nil }
            return (id, a)
        }
        return await Task.detached(priority: .userInitiated) {
            var map: [String: Int64] = [:]
            map.reserveCapacity(matchedAssets.count)
            for (id, phAsset) in matchedAssets {
                map[id] = AssetXRayAnalyzer.quickEstimatedBytes(for: phAsset)
            }
            return map
        }.value
    }

    // MARK: - 滑动窗口预热与防串图渐进式图片加载

    static var optimalDisplayTargetSize: CGSize {
        let scale = min(3.0, UIScreen.main.scale)
        let bounds = UIScreen.main.bounds
        let maxSide = min(1320.0, max(bounds.width, bounds.height) * scale * 0.92)
        return CGSize(width: maxSide, height: maxSide)
    }

    /// 同步零延迟读取内存级 GPU 预解码图像（命中耗时 < 0.001ms）
    func cachedDecodedImage(for assetID: String) -> (image: UIImage, backdrop: UIImage?, isFullQuality: Bool)? {
        guard let img = predecodedImages[assetID] else { return nil }
        return (img, prebakedAmbientBackdrops[assetID], predecodedFullQualityIDs.contains(assetID))
    }

    /// 后台离线生成 32x32 暗调氛围采样图：利用 GPU 硬件双线性插值放大天然呈现丝滑柔焦散景，彻底消除实时 Gaussian Blur 掉帧
    nonisolated static func makeTinyAmbientBackdrop(from source: UIImage) -> UIImage {
        let target = CGSize(width: 32, height: 32)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: target, format: fmt).image { ctx in
            UIColor(white: 0.08, alpha: 1.0).setFill()
            ctx.fill(CGRect(origin: .zero, size: target))
            source.draw(in: CGRect(origin: .zero, size: target))
            UIColor(white: 0.0, alpha: 0.38).setFill()
            ctx.fill(CGRect(origin: .zero, size: target), blendMode: .sourceAtop)
        }
    }

    func updateCachingWindow(around centerIndex: Int, in stream: [AssetStub]) {
        guard hasReadAccess, !stream.isEmpty else { return }
        let manager = obtainCachingManager()
        let lower = max(0, centerIndex - 1)
        let upper = min(stream.count - 1, centerIndex + 6)
        guard lower <= upper else { return }

        let windowStubs = Array(stream[lower...upper])
        let desiredIDs = Set(windowStubs.map(\.id))
        let toStopIDs = currentlyCachedIDs.subtracting(desiredIDs)
        let toStartIDs = desiredIDs.subtracting(currentlyCachedIDs)

        let targetSize = Self.optimalDisplayTargetSize
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true

        if !toStopIDs.isEmpty {
            let stopAssets = toStopIDs.compactMap { assetsByID[$0] }
            if !stopAssets.isEmpty {
                manager.stopCachingImages(for: stopAssets, targetSize: targetSize, contentMode: .aspectFit, options: options)
            }
            for evictID in toStopIDs {
                if let req = inFlightPredecodeRequests.removeValue(forKey: evictID) {
                    manager.cancelImageRequest(req)
                }
                predecodedImages.removeValue(forKey: evictID)
                prebakedAmbientBackdrops.removeValue(forKey: evictID)
                predecodedFullQualityIDs.remove(evictID)
            }
        }
        if !toStartIDs.isEmpty {
            let startAssets = toStartIDs.compactMap { assetsByID[$0] }
            if !startAssets.isEmpty {
                manager.startCachingImages(for: startAssets, targetSize: targetSize, contentMode: .aspectFit, options: options)
            }
        }
        currentlyCachedIDs = desiredIDs

        // 后台提前拉取并执行 preparingForDisplay() GPU 位图预解压（当前帧 + 后续 5 帧）
        let predecodeUpper = min(stream.count - 1, centerIndex + 5)
        if centerIndex <= predecodeUpper {
            for idx in max(0, centerIndex)...predecodeUpper {
                let id = stream[idx].id
                prewarmDecodedBitmapIfNeeded(for: id, manager: manager, targetSize: targetSize)
            }
        }
    }

    private func prewarmDecodedBitmapIfNeeded(
        for assetID: String,
        manager: PHCachingImageManager,
        targetSize: CGSize
    ) {
        guard !predecodedFullQualityIDs.contains(assetID),
              inFlightPredecodeRequests[assetID] == nil,
              let phAsset = assetsByID[assetID] else {
            return
        }

        let opts = PHImageRequestOptions()
        opts.deliveryMode = .opportunistic
        opts.resizeMode = .fast
        opts.isNetworkAccessAllowed = true

        let reqID = manager.requestImage(
            for: phAsset,
            targetSize: targetSize,
            contentMode: .aspectFit,
            options: opts
        ) { [weak self] rawImage, info in
            let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
            guard !isCancelled, let rawImage else { return }
            let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false

            Task.detached(priority: .userInitiated) {
                let gpuReady = rawImage.preparingForDisplay() ?? rawImage
                let tinyBackdrop = Self.makeTinyAmbientBackdrop(from: rawImage)
                await MainActor.run { [weak self] in
                    guard let self, self.currentlyCachedIDs.contains(assetID) else { return }
                    if !isDegraded || self.predecodedImages[assetID] == nil {
                        self.predecodedImages[assetID] = gpuReady
                        self.prebakedAmbientBackdrops[assetID] = tinyBackdrop
                    }
                    if !isDegraded {
                        self.predecodedFullQualityIDs.insert(assetID)
                        self.inFlightPredecodeRequests.removeValue(forKey: assetID)
                    }
                }
            }
        }
        inFlightPredecodeRequests[assetID] = reqID
    }

    func stopCachingWindow() {
        guard !currentlyCachedIDs.isEmpty || !predecodedImages.isEmpty else { return }
        for (_, req) in inFlightPredecodeRequests {
            cachingManager?.cancelImageRequest(req)
        }
        inFlightPredecodeRequests.removeAll()
        currentlyCachedIDs.removeAll()
        predecodedImages.removeAll()
        prebakedAmbientBackdrops.removeAll()
        predecodedFullQualityIDs.removeAll()
        cachingManager?.stopCachingImagesForAllAssets()
    }

    @discardableResult
    func requestProgressiveImage(
        for assetID: String,
        targetSize: CGSize? = nil,
        onCloudProgress: ((Double) -> Void)? = nil,
        onResult: @escaping (UIImage?, Bool) -> Void
    ) -> PHImageRequestID? {
        guard hasReadAccess, let phAsset = assetsByID[assetID] else {
            onResult(nil, false)
            return nil
        }

        // 若目标为标准舞台尺寸且已命中内存级 GPU 预解压图像，直接 0ms 返回！
        if targetSize == nil, let hit = cachedDecodedImage(for: assetID) {
            onResult(hit.image, !hit.isFullQuality)
            if hit.isFullQuality {
                return nil
            }
        }

        let manager = obtainCachingManager()
        let resolvedTargetSize = targetSize ?? Self.optimalDisplayTargetSize
        let isStandardStageRequest = (targetSize == nil)

        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        // 必须与 startCachingImages 保持完全一致的 .fast 以 100% 命中 PHCachingImageManager 缓存！
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        options.progressHandler = { progress, _, _, _ in
            Task { @MainActor in
                onCloudProgress?(progress)
            }
        }

        return manager.requestImage(
            for: phAsset,
            targetSize: resolvedTargetSize,
            contentMode: .aspectFit,
            options: options
        ) { [weak self] image, info in
            let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
            guard !isCancelled else { return }
            let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
            guard let image else {
                Task { @MainActor in onResult(nil, isDegraded) }
                return
            }

            Task.detached(priority: .userInitiated) {
                let decoded = isDegraded ? image : (image.preparingForDisplay() ?? image)
                let tinyBackdrop = isStandardStageRequest ? Self.makeTinyAmbientBackdrop(from: image) : nil
                await MainActor.run { [weak self] in
                    if isStandardStageRequest, let self, self.currentlyCachedIDs.contains(assetID) {
                        if !isDegraded || self.predecodedImages[assetID] == nil {
                            self.predecodedImages[assetID] = decoded
                            if let tinyBackdrop {
                                self.prebakedAmbientBackdrops[assetID] = tinyBackdrop
                            }
                        }
                        if !isDegraded {
                            self.predecodedFullQualityIDs.insert(assetID)
                        }
                    }
                    onResult(decoded, isDegraded)
                }
            }
        }
    }

    func cancelImageRequest(_ requestID: PHImageRequestID?) {
        guard let requestID else { return }
        cachingManager?.cancelImageRequest(requestID)
    }

    func requestLivePhoto(for assetID: String, onResult: @escaping (PHLivePhoto?) -> Void) -> PHImageRequestID? {
        guard hasReadAccess, let phAsset = assetsByID[assetID], phAsset.mediaSubtypes.contains(.photoLive) else {
            onResult(nil)
            return nil
        }
        let manager = obtainCachingManager()
        let options = PHLivePhotoRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true

        return manager.requestLivePhoto(
            for: phAsset,
            targetSize: Self.optimalDisplayTargetSize,
            contentMode: .aspectFit,
            options: options
        ) { livePhoto, info in
            let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
            guard !isCancelled else { return }
            Task { @MainActor in
                onResult(livePhoto)
            }
        }
    }

    func requestVideoPlayerItem(for assetID: String) async -> AVPlayerItem? {
        guard hasReadAccess, let phAsset = assetsByID[assetID], phAsset.mediaType == .video else { return nil }
        let manager = obtainCachingManager()
        return await withCheckedContinuation { continuation in
            let options = PHVideoRequestOptions()
            options.deliveryMode = .automatic
            options.isNetworkAccessAllowed = true

            let lock = NSLock()
            var didResume = false

            manager.requestPlayerItem(forVideo: phAsset, options: options) { item, _ in
                lock.lock()
                let shouldResume = !didResume
                didResume = true
                lock.unlock()
                if shouldResume {
                    continuation.resume(returning: item)
                }
            }
        }
    }

    // MARK: - 收藏切换与官方单次确认移入“最近删除”

    func toggleFavorite(for assetID: String) async -> Bool {
        guard hasReadAccess, let phAsset = assetsByID[assetID] else { return false }
        let currentFav = stubsByID[assetID]?.isFavorite ?? phAsset.isFavorite
        let targetState = !currentFav
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let req = PHAssetChangeRequest(for: phAsset)
                req.isFavorite = targetState
            }
            if let refreshedAsset = PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil).firstObject {
                assetsByID[assetID] = refreshedAsset
            }
            if let old = stubsByID[assetID] {
                let updated = old.withFavorite(targetState)
                stubsByID[assetID] = updated
                if let idx = allStubs.firstIndex(where: { $0.id == assetID }) {
                    allStubs[idx] = updated
                }
                if updated.mediaKind == .screenshot {
                    rebuildScreenshotCaches()
                }
            }
            return targetState
        } catch {
            return currentFav
        }
    }

    /// 触发 iOS 官方单次确认弹窗，将暂存箱中经过用户二次核验的照片移入系统“最近删除”（享 30 天兜底）
    func commitStagedDeletionToSystemTrash(assetIDs: [String]) async throws -> [String] {
        guard hasReadAccess else { return [] }
        let validAssets = assetIDs.compactMap { assetsByID[$0] }
        guard !validAssets.isEmpty else { return [] }
        let targetIDs = validAssets.map(\.localIdentifier)

        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(validAssets as NSArray)
        }
        return targetIDs
    }
}

extension PhotoLibraryService: PHPhotoLibraryChangeObserver {
    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.reloadDebounceTask?.cancel()
            self.reloadDebounceTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 400_000_000)
                guard !Task.isCancelled else { return }
                await self?.reloadLibraryIndex()
            }
        }
    }
}

private struct IndexedLibraryPayload: @unchecked Sendable {
    let stubs: [AssetStub]
    let assetsByID: [String: PHAsset]
    let slices: [MonthSlice]
    let clusters: [MomentCluster]
    let clusterMap: [String: MomentCluster]
}
