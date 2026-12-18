import SwiftUI
import Photos

/// 双图同步联动缩放与平移显微镜组件：双指缩放或单指拖拽任一画面，另一画面实时对齐同一相对焦点
struct SyncZoomImageView: View {
    let assetID: String
    @ObservedObject var library: PhotoLibraryService

    @Binding var scale: CGFloat
    @Binding var normalizedOffset: CGSize

    @State private var image: UIImage?
    @State private var requestID: PHImageRequestID?
    @State private var gestureBaseScale: CGFloat = 1.0
    @State private var gestureBaseOffset: CGSize = .zero
    @State private var isPinchingLocal: Bool = false
    @State private var isDraggingLocal: Bool = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color(red: 0.05, green: 0.07, blue: 0.10)

                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(scale)
                        .offset(
                            x: normalizedOffset.width * geo.size.width,
                            y: normalizedOffset.height * geo.size.height
                        )
                } else {
                    ProgressView()
                        .tint(PPTheme.iceSilver.opacity(0.75))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .contentShape(Rectangle())
            .gesture(
                SimultaneousGesture(
                    MagnificationGesture()
                        .onChanged { value in
                            isPinchingLocal = true
                            let proposed = gestureBaseScale * value
                            let clamped = min(max(1.0, proposed), 5.0)
                            scale = clamped
                            if clamped <= 1.02 {
                                normalizedOffset = .zero
                                gestureBaseOffset = .zero
                            } else {
                                let maxNorm = (clamped - 1.0) * 0.48
                                normalizedOffset = CGSize(
                                    width: min(max(normalizedOffset.width, -maxNorm), maxNorm),
                                    height: min(max(normalizedOffset.height, -maxNorm), maxNorm)
                                )
                            }
                        }
                        .onEnded { _ in
                            isPinchingLocal = false
                            gestureBaseScale = scale
                            gestureBaseOffset = normalizedOffset
                            if scale <= 1.02 {
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                    scale = 1.0
                                    normalizedOffset = .zero
                                }
                                gestureBaseScale = 1.0
                                gestureBaseOffset = .zero
                            }
                        },
                    DragGesture(minimumDistance: 8)
                        .onChanged { drag in
                            guard scale > 1.05, geo.size.width > 1, geo.size.height > 1 else { return }
                            isDraggingLocal = true
                            let maxNorm = (scale - 1.0) * 0.48
                            let nx = gestureBaseOffset.width + (drag.translation.width / geo.size.width)
                            let ny = gestureBaseOffset.height + (drag.translation.height / geo.size.height)
                            normalizedOffset = CGSize(
                                width: min(max(nx, -maxNorm), maxNorm),
                                height: min(max(ny, -maxNorm), maxNorm)
                            )
                        }
                        .onEnded { _ in
                            isDraggingLocal = false
                            gestureBaseOffset = normalizedOffset
                        }
                )
            )
            .onTapGesture(count: 2) {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                    if scale > 1.2 {
                        scale = 1.0
                        normalizedOffset = .zero
                        gestureBaseScale = 1.0
                        gestureBaseOffset = .zero
                    } else {
                        scale = 2.6
                        gestureBaseScale = 2.6
                    }
                }
            }
        }
        .onChange(of: scale) { newScale in
            if !isPinchingLocal {
                gestureBaseScale = newScale
            }
            if newScale <= 1.001 {
                gestureBaseScale = 1.0
                gestureBaseOffset = .zero
            }
        }
        .onChange(of: normalizedOffset) { newOffset in
            if !isDraggingLocal {
                gestureBaseOffset = newOffset
            }
        }
        .task(id: assetID) {
            loadAssetImage(for: assetID)
        }
        .onDisappear {
            library.cancelImageRequest(requestID)
            requestID = nil
        }
    }

    private func loadAssetImage(for targetID: String) {
        library.cancelImageRequest(requestID)
        image = nil
        requestID = library.requestProgressiveImage(for: targetID) { loadedImage, _ in
            guard targetID == self.assetID, let loadedImage else { return }
            self.image = loadedImage
        }
    }
}
