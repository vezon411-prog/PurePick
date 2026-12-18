import SwiftUI
import Photos

/// 独立照片/实况/视频舞台卡片（App Store 圆润悬浮画框 + 自适应照片毛玻璃徽章 + 丝滑淡入过渡）
struct SingleAssetStageCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let stub: AssetStub
    let xray: AssetXRayReport?
    let showXRay: Bool
    @ObservedObject var library: PhotoLibraryService
    let isForegroundCard: Bool

    @State private var image: UIImage?
    @State private var livePhoto: PHLivePhoto?
    @State private var playLiveTrigger: Bool = false
    @State private var cloudProgress: Double?
    @State private var imageReqID: PHImageRequestID?
    @State private var liveReqID: PHImageRequestID?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(colorScheme == .dark ? Color(white: 0.09) : Color(white: 0.95))

            if stub.mediaKind == .video && isForegroundCard {
                InlineVideoPreviewView(assetID: stub.id, library: library)
            } else if let livePhoto, stub.mediaKind == .livePhoto, isForegroundCard {
                ZStack {
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                    }
                    LivePhotoPreviewRepresentable(livePhoto: livePhoto, playbackTrigger: $playLiveTrigger)
                }
            } else if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .transition(.opacity)
                    .accessibilityLabel("\(stub.mediaKind.badgeTitle)，拍摄于 \(stub.formattedCreationDate)")
            } else {
                ProgressView()
                    .tint(PPTheme.accentBlue)
            }

            VStack {
                topBadgesRow
                    .padding(14)

                Spacer()

                if showXRay && isForegroundCard {
                    xrayHudBar
                        .padding(12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(PPTheme.springSnappy, value: showXRay)
            .animation(PPTheme.springSnappy, value: stub.isFavorite)
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(
                    Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.07),
                    lineWidth: 0.6
                )
        )
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.34 : 0.11),
            radius: 20,
            x: 0,
            y: 10
        )
        .task(id: stub.id) {
            loadVisualContent(for: stub.id)
        }
        .onDisappear {
            library.cancelImageRequest(imageReqID)
            library.cancelImageRequest(liveReqID)
            imageReqID = nil
            liveReqID = nil
        }
    }

    private var topBadgesRow: some View {
        HStack(spacing: 8) {
            if stub.mediaKind == .livePhoto && isForegroundCard {
                Button {
                    triggerLivePhotoPlayback()
                } label: {
                    Label("实况 · 点按播放", systemImage: "livephoto.play")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 34)
                        .photoOverlayFrost(cornerRadius: 18)
                }
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 18))
                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                .accessibilityLabel("播放实况照片动态与声音")
            } else {
                Label(stub.mediaKind.badgeTitle, systemImage: stub.mediaKind.systemIcon)
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .photoOverlayFrost(cornerRadius: 18)
            }

            if stub.isHDR {
                Text("HDR")
                    .font(.caption2.weight(.bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .photoOverlayFrost(cornerRadius: 14)
            }

            if let dur = stub.durationBadge {
                Text(dur)
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .photoOverlayFrost(cornerRadius: 18)
            }

            Spacer()

            if let cp = cloudProgress, cp < 0.99 {
                Text("iCloud \(Int(cp * 100))%")
                    .font(.caption2.monospacedDigit().weight(.medium))
                    .foregroundColor(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .photoOverlayFrost(cornerRadius: 18)
            }

            if stub.isFavorite {
                Image(systemName: "heart.fill")
                    .font(.caption)
                    .foregroundColor(Color(red: 1.0, green: 0.34, blue: 0.44))
                    .padding(8)
                    .photoOverlayFrost(cornerRadius: 18)
                    .transition(.scale.combined(with: .opacity))
                    .accessibilityLabel("已在系统相册收藏")
            }
        }
    }

    private var xrayHudBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    if let xray {
                        Text(xray.formatBadge)
                            .font(.caption2.weight(.bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.20), in: RoundedRectangle(cornerRadius: 5))

                        Text(xray.formattedSize)
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundColor(xray.isHeavyFile ? Color(red: 1.0, green: 0.80, blue: 0.35) : .white)
                            .numericRollTransition()

                        Text("·")
                            .foregroundColor(.white.opacity(0.55))

                        Text(xray.sharpnessHint)
                            .font(.caption2)
                            .foregroundColor(
                                xray.sharpnessScore >= 72
                                    ? Color(red: 0.45, green: 0.95, blue: 0.65)
                                    : .white.opacity(0.88)
                            )
                    } else {
                        Text("\(stub.resolutionBadge) · 读取照片信息中…")
                            .font(.caption2)
                            .foregroundColor(.white.opacity(0.85))
                    }
                }

                Text("\(stub.formattedCreationDate)  ·  \(stub.resolutionBadge)")
                    .font(.caption2.monospacedDigit())
                    .foregroundColor(.white.opacity(0.75))
            }
            Spacer()
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .photoOverlayFrost(cornerRadius: 16)
        .accessibilityElement(children: .combine)
    }

    private func loadVisualContent(for targetID: String) {
        library.cancelImageRequest(imageReqID)
        library.cancelImageRequest(liveReqID)
        image = nil
        livePhoto = nil
        cloudProgress = nil

        imageReqID = library.requestProgressiveImage(
            for: targetID,
            onCloudProgress: { prog in
                if targetID == self.stub.id {
                    self.cloudProgress = prog
                }
            },
            onResult: { img, isDegraded in
                guard targetID == self.stub.id, let img else { return }
                withAnimation(.easeOut(duration: 0.16)) {
                    self.image = img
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
