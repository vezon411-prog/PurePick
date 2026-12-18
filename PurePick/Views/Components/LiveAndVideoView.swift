import SwiftUI
import PhotosUI
import AVKit
import AVFoundation

/// 原生 PHLivePhotoView 包装器：禁用内置长按手势抢占，统一由按钮触发完整实况与声音回放
struct LivePhotoPreviewRepresentable: UIViewRepresentable {
    let livePhoto: PHLivePhoto
    @Binding var playbackTrigger: Bool

    func makeUIView(context: Context) -> PHLivePhotoView {
        let view = PHLivePhotoView()
        view.contentMode = .scaleAspectFit
        view.isMuted = false
        view.playbackGestureRecognizer.isEnabled = false
        view.livePhoto = livePhoto
        return view
    }

    func updateUIView(_ uiView: PHLivePhotoView, context: Context) {
        uiView.playbackGestureRecognizer.isEnabled = false
        if uiView.livePhoto !== livePhoto {
            uiView.livePhoto = livePhoto
        }
        if playbackTrigger {
            try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            uiView.startPlayback(with: .full)
            DispatchQueue.main.async {
                playbackTrigger = false
            }
        }
    }
}

/// 轻量内联视频播放器：默认静音混音循环预览（不打断后台音乐），支持一键开声，销毁时弱引用防泄漏
struct InlineVideoPreviewView: View {
    let assetID: String
    @ObservedObject var library: PhotoLibraryService

    @State private var player: AVPlayer?
    @State private var isMuted: Bool = true
    @State private var isLoading: Bool = true
    @State private var loopObserver: NSObjectProtocol?

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if let player {
                VideoPlayer(player: player)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            } else if isLoading {
                ProgressView("正在加载视频流…")
                    .tint(.white)
                    .foregroundColor(.white.opacity(0.8))
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.title2)
                    Text("无法预览该视频（可能尚在 iCloud）")
                        .font(.caption)
                }
                .foregroundColor(.white.opacity(0.75))
            }

            if player != nil {
                Button {
                    isMuted.toggle()
                    if !isMuted {
                        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [.duckOthers])
                        try? AVAudioSession.sharedInstance().setActive(true)
                    } else {
                        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
                    }
                    player?.isMuted = isMuted
                } label: {
                    Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.callout.weight(.semibold))
                        .foregroundColor(.white)
                        .frame(width: 44, height: 44)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .padding(14)
                .accessibilityLabel(isMuted ? "开启视频声音" : "关闭视频声音")
            }
        }
        .task(id: assetID) {
            cleanupPlayer()
            isLoading = true
            try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            if let item = await library.requestVideoPlayerItem(for: assetID) {
                guard !Task.isCancelled else { return }
                let avPlayer = AVPlayer(playerItem: item)
                avPlayer.isMuted = isMuted
                self.loopObserver = NotificationCenter.default.addObserver(
                    forName: .AVPlayerItemDidPlayToEndTime,
                    object: item,
                    queue: .main
                ) { [weak avPlayer] _ in
                    avPlayer?.seek(to: .zero)
                    avPlayer?.play()
                }
                self.player = avPlayer
                self.isLoading = false
                avPlayer.play()
            } else if !Task.isCancelled {
                self.isLoading = false
            }
        }
        .onDisappear {
            cleanupPlayer()
        }
    }

    private func cleanupPlayer() {
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        if let loopObserver {
            NotificationCenter.default.removeObserver(loopObserver)
            self.loopObserver = nil
        }
    }
}
