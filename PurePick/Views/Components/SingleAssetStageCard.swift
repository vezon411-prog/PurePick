import SwiftUI
import Photos

/// 独立解耦的单张照片/实况/视频主舞台卡片组件（遵循 Apple HIG 对比度、44pt 热区与无障碍规范）
struct SingleAssetStageCard: View {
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
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color(red: 0.055, green: 0.075, blue: 0.105))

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
                    .accessibilityLabel("\(stub.mediaKind.badgeTitle)，拍摄于 \(stub.formattedCreationDate)")
            } else {
                ProgressView()
                    .tint(PPTheme.iceSilver.opacity(0.75))
            }

            VStack {
                topBadgesRow
                    .padding(14)

                Spacer()

                if showXRay && isForegroundCard {
                    xrayHudBar
                        .padding(12)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.22), Color.white.opacity(0.06)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.75
                )
        )
        .shadow(color: Color.black.opacity(0.32), radius: 18, x: 0, y: 10)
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
                    Label("实况 · 播放", systemImage: "livephoto.play")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(PPTheme.textPrimary)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .photoOverlayFrost(cornerRadius: 20, rimOpacity: 0.24)
                }
                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
                .accessibilityLabel("播放实况照片动态与声音")
            } else {
                Label(stub.mediaKind.badgeTitle, systemImage: stub.mediaKind.systemIcon)
                    .font(.caption2.weight(.medium))
                    .foregroundColor(PPTheme.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .photoOverlayFrost(cornerRadius: 20, rimOpacity: 0.18)
            }

            if stub.isHDR {
                Text("HDR")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(PPTheme.iceSilver)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .photoOverlayFrost(cornerRadius: 14, rimOpacity: 0.18)
            }

            if let dur = stub.durationBadge {
                Text(dur)
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundColor(PPTheme.textPrimary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .photoOverlayFrost(cornerRadius: 20, rimOpacity: 0.18)
            }

            Spacer()

            if let cp = cloudProgress, cp < 0.99 {
                Text("iCloud \(Int(cp * 100))%")
                    .font(.caption2.monospacedDigit().weight(.medium))
                    .foregroundColor(PPTheme.frostBlue)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .photoOverlayFrost(cornerRadius: 20, rimOpacity: 0.18)
            }

            if stub.isFavorite {
                Image(systemName: "heart.fill")
                    .font(.caption)
                    .foregroundColor(PPTheme.trashRose)
                    .padding(8)
                    .photoOverlayFrost(cornerRadius: 18, rimOpacity: 0.20)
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
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(PPTheme.iceSilver)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))

                        Text(xray.formattedSize)
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundColor(xray.isHeavyFile ? PPTheme.frostBlue : PPTheme.textPrimary)

                        Text("·")
                            .foregroundColor(PPTheme.textMuted)

                        Text(xray.sharpnessHint)
                            .font(.caption2)
                            .foregroundColor(
                                xray.sharpnessScore >= 72 ? PPTheme.keepMint : PPTheme.textSecondary
                            )
                    } else {
                        Text("\(stub.resolutionBadge) · 正在读取详情…")
                            .font(.caption2)
                            .foregroundColor(PPTheme.textSecondary)
                    }
                }

                Text("\(stub.formattedCreationDate)  ·  \(stub.resolutionBadge)")
                    .font(.caption2.monospacedDigit())
                    .foregroundColor(PPTheme.textSecondary.opacity(0.82))
            }
            Spacer()
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .photoOverlayFrost(cornerRadius: 15, rimOpacity: 0.20)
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
                self.image = img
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
