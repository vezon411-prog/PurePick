import SwiftUI
import Photos
import UIKit

/// Tinder 风格全幅沉浸式照片卡片（同步命中 GPU 预解压缓存零菊花闪烁 + 同色系柔焦氛围底衬消除灰边 + 底部电影感渐变信息栏）
struct SingleAssetStageCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let stub: AssetStub
    let xray: AssetXRayReport?
    let showXRay: Bool
    let momentCluster: MomentCluster?
    @ObservedObject var library: PhotoLibraryService
    let isForegroundCard: Bool
    var onOpenMomentArena: (() -> Void)? = nil

    @State private var image: UIImage?
    @State private var ambientBackdrop: UIImage?
    @State private var isCoverFillMode: Bool = false
    @State private var livePhoto: PHLivePhoto?
    @State private var playLiveTrigger: Bool = false
    @State private var cloudProgress: Double?
    @State private var imageReqID: PHImageRequestID?
    @State private var liveReqID: PHImageRequestID?

    init(
        stub: AssetStub,
        xray: AssetXRayReport?,
        showXRay: Bool,
        momentCluster: MomentCluster? = nil,
        library: PhotoLibraryService,
        isForegroundCard: Bool,
        onOpenMomentArena: (() -> Void)? = nil
    ) {
        self.stub = stub
        self.xray = xray
        self.showXRay = showXRay
        self.momentCluster = momentCluster
        self.library = library
        self.isForegroundCard = isForegroundCard
        self.onOpenMomentArena = onOpenMomentArena
        // 初始化瞬间同步直读内存级 GPU 预解压位图与预烘焙柔焦底图，彻底消灭切卡灰屏、加载菊花与实时高斯模糊开销！
        let cached = library.cachedDecodedImage(for: stub.id)
        _image = State(initialValue: cached?.image)
        _ambientBackdrop = State(initialValue: cached?.backdrop)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // 1. 纯净实体不透明卡片基底（绝不半透明透底重影）
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(
                        colorScheme == .dark
                            ? Color(red: 0.08, green: 0.08, blue: 0.10)
                            : Color(red: 0.12, green: 0.13, blue: 0.16)
                    )

                // 2. 画面层：同色系暗调柔焦氛围底衬 + 高清锐利主画面（彻底告别死板浅灰留白条）
                if stub.mediaKind == .video && isForegroundCard {
                    InlineVideoPreviewView(assetID: stub.id, library: library)
                        .frame(width: geo.size.width, height: geo.size.height)
                } else if let livePhoto, stub.mediaKind == .livePhoto, isForegroundCard {
                    ZStack {
                        if let image {
                            photoCanvasLayers(uiImage: image, size: geo.size)
                        }
                        LivePhotoPreviewRepresentable(livePhoto: livePhoto, playbackTrigger: $playLiveTrigger)
                            .frame(width: geo.size.width, height: geo.size.height)
                    }
                } else if let image {
                    photoCanvasLayers(uiImage: image, size: geo.size)
                        .accessibilityLabel("\(stub.mediaKind.badgeTitle)，拍摄于 \(stub.formattedCreationDate)")
                } else {
                    ProgressView()
                        .tint(.white)
                }

                // 3. Tinder 标志性底部电影感暗角渐变遮罩（仅顶层前景卡渲染文字与渐变层，底层叠卡保持极简 GPU 双纹理！）
                if isForegroundCard {
                    VStack(spacing: 0) {
                        LinearGradient(
                            colors: [Color.black.opacity(0.34), Color.clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 72)

                        Spacer(minLength: 0)

                        LinearGradient(
                            colors: [
                                Color.clear,
                                Color.black.opacity(0.26),
                                Color.black.opacity(0.78)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: showXRay ? 146 : 114)
                    }
                    .allowsHitTesting(false)

                    VStack {
                        topOverlayRow
                            .padding(.horizontal, 14)
                            .padding(.top, 12)

                        Spacer(minLength: 0)

                        bottomTinderInfoOverlay
                            .padding(.horizontal, 16)
                            .padding(.bottom, 16)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.20 : 0.45),
                                Color.black.opacity(0.18)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.9
                    )
            )
        }
        .task(id: stub.id) {
            loadVisualContentIfNeeded(for: stub.id)
        }
        .onDisappear {
            library.cancelImageRequest(imageReqID)
            library.cancelImageRequest(liveReqID)
            imageReqID = nil
            liveReqID = nil
        }
    }

    @ViewBuilder
    private func photoCanvasLayers(uiImage: UIImage, size: CGSize) -> some View {
        ZStack {
            if !isCoverFillMode {
                // 使用 32x32 离线预烘焙散景图 + GPU 硬件双线性平滑放大，0 离屏高斯模糊开销！
                if let backdrop = ambientBackdrop {
                    Image(uiImage: backdrop)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: size.width, height: size.height)
                        .clipped()
                        .allowsHitTesting(false)
                }

                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size.width, height: size.height)
            } else {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .clipped()
            }
        }
    }

    // MARK: - 顶部极简状态胶囊与满幅切换

    private var topOverlayRow: some View {
        HStack(spacing: 8) {
            if stub.mediaKind == .livePhoto && isForegroundCard {
                Button {
                    triggerLivePhotoPlayback()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "livephoto.play")
                            .font(.caption.weight(.bold))
                        Text("实况")
                            .font(.caption.weight(.bold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.42), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.24), lineWidth: 0.6))
                }
                .buttonStyle(.plain)
                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                .accessibilityLabel("播放实况照片动态与声音")
            } else if stub.mediaKind != .photo {
                HStack(spacing: 4) {
                    Image(systemName: stub.mediaKind.systemIcon)
                        .font(.caption2.weight(.bold))
                    Text(stub.mediaKind.badgeTitle)
                        .font(.caption2.weight(.bold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.black.opacity(0.40), in: Capsule())
            }

            if stub.isHDR {
                Text("HDR")
                    .font(.caption2.weight(.heavy))
                    .foregroundColor(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.38), in: Capsule())
            }

            if let dur = stub.durationBadge {
                Text(dur)
                    .font(.caption2.monospacedDigit().weight(.bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.42), in: Capsule())
            }

            Spacer()

            if let cp = cloudProgress, cp < 0.99 {
                Text("iCloud \(Int(cp * 100))%")
                    .font(.caption2.monospacedDigit().weight(.bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.45), in: Capsule())
            }

            if isForegroundCard && stub.mediaKind != .video {
                Button {
                    HapticEngine.shared.thresholdTick()
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.8)) {
                        isCoverFillMode.toggle()
                    }
                } label: {
                    Image(systemName: isCoverFillMode ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.white)
                        .frame(width: 32, height: 32)
                        .background(Color.black.opacity(0.38), in: Circle())
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.6))
                }
                .buttonStyle(.plain)
                .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                .accessibilityLabel(isCoverFillMode ? "切换为完整显示整张照片" : "切换为满幅铺满卡片")
            }
        }
    }

    // MARK: - 底部 Tinder 风格个人信息栏式照片元数据 + 内嵌连拍对比入口

    private var bottomTinderInfoOverlay: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(stub.formattedCreationDate)
                            .font(.headline.monospacedDigit().weight(.heavy))
                            .foregroundColor(.white)
                            .shadow(color: .black.opacity(0.35), radius: 3, y: 1)

                        if stub.isFavorite {
                            Image(systemName: "heart.fill")
                                .font(.subheadline)
                                .foregroundColor(Color(red: 1.0, green: 0.27, blue: 0.36))
                                .transition(.scale.combined(with: .opacity))
                        }
                    }

                    // 紧凑单行胶囊标签（Tinder 兴趣标签风格）
                    HStack(spacing: 6) {
                        infoChip(text: stub.resolutionBadge, tint: .white.opacity(0.9))

                        if showXRay, let xray {
                            infoChip(text: xray.formatBadge, tint: .white.opacity(0.92))
                            infoChip(
                                text: xray.formattedSize,
                                tint: xray.isHeavyFile ? Color(red: 1.0, green: 0.82, blue: 0.32) : .white
                            )
                            infoChip(
                                text: xray.sharpnessHint,
                                tint: xray.sharpnessScore >= 72
                                    ? Color(red: 0.30, green: 0.96, blue: 0.66)
                                    : .white.opacity(0.88)
                            )
                        } else if showXRay {
                            infoChip(
                                text: ByteFormatterUtil.format(bytes: PhotoLibraryService.fastEstimatedBytes(for: [stub])),
                                tint: .white.opacity(0.88)
                            )
                        }
                    }
                }

                Spacer(minLength: 6)

                if isForegroundCard, let cluster = momentCluster, let onOpenMomentArena {
                    Button(action: onOpenMomentArena) {
                        HStack(spacing: 5) {
                            Image(systemName: "square.on.square.intersection.dashed")
                                .font(.caption.weight(.bold))
                            Text("连拍 \(cluster.count)")
                                .font(.caption.weight(.heavy))
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.black))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            LinearGradient(
                                colors: [
                                    Color(red: 1.0, green: 0.27, blue: 0.48),
                                    Color(red: 1.0, green: 0.48, blue: 0.28)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            in: Capsule()
                        )
                        .shadow(color: Color(red: 1.0, green: 0.27, blue: 0.48).opacity(0.42), radius: 8, y: 3)
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 18))
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("deck_arena_pill")
                    .accessibilityLabel("发现连拍 \(cluster.count) 张，点击进入双图同步放大对比")
                }
            }
        }
    }

    private func infoChip(text: String, tint: Color) -> some View {
        Text(text)
            .font(.caption2.monospacedDigit().weight(.bold))
            .foregroundColor(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.16), in: Capsule())
    }

    private func loadVisualContentIfNeeded(for targetID: String) {
        library.cancelImageRequest(imageReqID)
        library.cancelImageRequest(liveReqID)
        livePhoto = nil
        cloudProgress = nil

        if let hit = library.cachedDecodedImage(for: targetID) {
            self.image = hit.image
            if let bg = hit.backdrop {
                self.ambientBackdrop = bg
            }
            if hit.isFullQuality {
                return
            }
        }

        imageReqID = library.requestProgressiveImage(
            for: targetID,
            onCloudProgress: { prog in
                if targetID == self.stub.id {
                    self.cloudProgress = prog
                }
            },
            onResult: { img, isDegraded in
                guard targetID == self.stub.id, let img else { return }
                self.image = img
                if let bg = library.cachedDecodedImage(for: targetID)?.backdrop {
                    self.ambientBackdrop = bg
                } else if self.ambientBackdrop == nil {
                    self.ambientBackdrop = PhotoLibraryService.makeTinyAmbientBackdrop(from: img)
                }
                if !isDegraded {
                    self.cloudProgress = nil
                }
            }
        )
    }

    private func triggerLivePhotoPlayback() {
        HapticEngine.shared.thresholdTick()
        if livePhoto != nil {
            playLiveTrigger = true
            return
        }
        let targetID = stub.id
        liveReqID = library.requestLivePhoto(for: targetID) { fetched in
            guard targetID == self.stub.id, let fetched else { return }
            self.livePhoto = fetched
            self.playLiveTrigger = true
        }
    }
}
