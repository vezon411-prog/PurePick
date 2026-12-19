import SwiftUI
import Photos
import UIKit

// MARK: - 120Hz 零视图树膨胀 Canvas 物理粒子特效系统（空闲时自动完全卸载零耗电）

enum ArcadeParticleStyle: Sendable {
    case goldSparks
    case crimsonSparks
    case emeraldSparks
    case foilShavings
    case bubbleDroplets
    case confettiCelebrate
    case reactorOrbs
}

struct ArcadeParticleSeed: Sendable {
    let angle: Double
    let speed: Double
    let size: Double
    let spinSpeed: Double
    let gravity: Double
    let color: Color
    let isRibbon: Bool
    let isRingWave: Bool
}

struct ArcadeParticleBurst: Identifiable, Sendable {
    let id = UUID()
    let originNormalized: CGPoint // 0...1 相对舞台坐标，或绝对坐标配合 useAbsolutePoint
    let useAbsolutePoint: Bool
    let createdAt: TimeInterval
    let duration: TimeInterval
    let seeds: [ArcadeParticleSeed]
}

@MainActor
final class ArcadeVFXController: ObservableObject {
    @Published private(set) var bursts: [ArcadeParticleBurst] = []

    func emit(
        _ style: ArcadeParticleStyle,
        at point: CGPoint = CGPoint(x: 0.5, y: 0.5),
        isAbsolute: Bool = false,
        intensity: Int = 24
    ) {
        let now = Date().timeIntervalSinceReferenceDate
        let duration: TimeInterval
        var seeds: [ArcadeParticleSeed] = []

        switch style {
        case .goldSparks:
            duration = 0.78
            let palette: [Color] = [
                Color(red: 1.0, green: 0.86, blue: 0.32),
                Color(red: 1.0, green: 0.68, blue: 0.14),
                Color.white
            ]
            seeds.append(ArcadeParticleSeed(angle: 0, speed: 175, size: 3.0, spinSpeed: 0, gravity: 0, color: palette[0], isRibbon: false, isRingWave: true))
            for i in 0..<intensity {
                let base = (Double(i) / Double(max(1, intensity))) * 2.0 * .pi
                seeds.append(
                    ArcadeParticleSeed(
                        angle: base + Double.random(in: -0.22...0.22),
                        speed: Double.random(in: 90...280),
                        size: Double.random(in: 3.5...7.5),
                        spinSpeed: Double.random(in: -8...8),
                        gravity: 280,
                        color: palette[i % palette.count],
                        isRibbon: false,
                        isRingWave: false
                    )
                )
            }

        case .emeraldSparks, .crimsonSparks:
            duration = 0.68
            let isKeep = (style == .emeraldSparks)
            let palette: [Color] = isKeep
                ? [Color(red: 0.22, green: 0.95, blue: 0.56), Color(red: 0.18, green: 0.82, blue: 0.96), .white]
                : [Color(red: 1.0, green: 0.34, blue: 0.30), Color(red: 1.0, green: 0.64, blue: 0.18), .white]
            seeds.append(ArcadeParticleSeed(angle: 0, speed: 160, size: 2.5, spinSpeed: 0, gravity: 0, color: palette[0], isRibbon: false, isRingWave: true))
            for i in 0..<intensity {
                seeds.append(
                    ArcadeParticleSeed(
                        angle: Double.random(in: 0...(2.0 * .pi)),
                        speed: Double.random(in: 80...245),
                        size: Double.random(in: 3.2...6.8),
                        spinSpeed: Double.random(in: -6...6),
                        gravity: 240,
                        color: palette[i % palette.count],
                        isRibbon: false,
                        isRingWave: false
                    )
                )
            }

        case .foilShavings:
            duration = 0.45
            let palette: [Color] = [
                Color(white: 0.94),
                Color(red: 0.78, green: 0.84, blue: 1.0),
                Color(red: 0.92, green: 0.74, blue: 1.0)
            ]
            let count = min(10, max(4, intensity))
            for i in 0..<count {
                seeds.append(
                    ArcadeParticleSeed(
                        angle: Double.random(in: 0...(2.0 * .pi)),
                        speed: Double.random(in: 45...140),
                        size: Double.random(in: 3.0...6.2),
                        spinSpeed: Double.random(in: -12...12),
                        gravity: 340,
                        color: palette[i % palette.count],
                        isRibbon: true,
                        isRingWave: false
                    )
                )
            }

        case .bubbleDroplets:
            duration = 0.62
            let palette: [Color] = [
                Color(red: 0.42, green: 0.90, blue: 1.0),
                Color(red: 0.88, green: 0.66, blue: 1.0),
                Color.white
            ]
            seeds.append(ArcadeParticleSeed(angle: 0, speed: 155, size: 2.8, spinSpeed: 0, gravity: 0, color: palette[0], isRibbon: false, isRingWave: true))
            for i in 0..<18 {
                let a = (Double(i) / 18.0) * 2.0 * .pi + Double.random(in: -0.15...0.15)
                seeds.append(
                    ArcadeParticleSeed(
                        angle: a,
                        speed: Double.random(in: 95...220),
                        size: Double.random(in: 3.5...7.2),
                        spinSpeed: 0,
                        gravity: 210,
                        color: palette[i % palette.count],
                        isRibbon: false,
                        isRingWave: false
                    )
                )
            }

        case .confettiCelebrate:
            duration = 1.25
            let palette: [Color] = [
                Color(red: 1.0, green: 0.80, blue: 0.16),
                Color(red: 0.18, green: 0.78, blue: 1.0),
                Color(red: 0.98, green: 0.30, blue: 0.56),
                Color(red: 0.24, green: 0.90, blue: 0.52),
                Color(red: 0.64, green: 0.40, blue: 1.0)
            ]
            for i in 0..<42 {
                let upwardAngle = Double.random(in: (-0.88 * .pi)...(-0.12 * .pi))
                seeds.append(
                    ArcadeParticleSeed(
                        angle: upwardAngle,
                        speed: Double.random(in: 170...420),
                        size: Double.random(in: 5.5...9.5),
                        spinSpeed: Double.random(in: -14...14),
                        gravity: 420,
                        color: palette[i % palette.count],
                        isRibbon: true,
                        isRingWave: false
                    )
                )
            }

        case .reactorOrbs:
            duration = 0.72
            let palette: [Color] = [
                Color(red: 0.12, green: 0.96, blue: 0.84),
                Color(red: 0.22, green: 0.68, blue: 1.0),
                Color.white
            ]
            seeds.append(ArcadeParticleSeed(angle: 0, speed: 180, size: 2.8, spinSpeed: 0, gravity: 0, color: palette[0], isRibbon: false, isRingWave: true))
            for i in 0..<22 {
                let upward = Double.random(in: (-0.82 * .pi)...(-0.18 * .pi))
                seeds.append(
                    ArcadeParticleSeed(
                        angle: upward,
                        speed: Double.random(in: 150...330),
                        size: Double.random(in: 4.5...8.5),
                        spinSpeed: 0,
                        gravity: -160, // 反重力向上方聚变能量舱汇聚
                        color: palette[i % palette.count],
                        isRibbon: false,
                        isRingWave: false
                    )
                )
            }
        }

        let burst = ArcadeParticleBurst(
            originNormalized: point,
            useAbsolutePoint: isAbsolute,
            createdAt: now,
            duration: duration,
            seeds: seeds
        )
        bursts.append(burst)
        let burstID = burst.id

        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64((duration + 0.06) * 1_000_000_000))
            self?.bursts.removeAll { $0.id == burstID }
        }
    }
}

struct ArcadeParticleOverlay: View {
    @ObservedObject var vfx: ArcadeVFXController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !vfx.bursts.isEmpty && !reduceMotion {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                let now = timeline.date.timeIntervalSinceReferenceDate
                Canvas { context, size in
                    for burst in vfx.bursts {
                        let elapsed = now - burst.createdAt
                        guard elapsed >= 0, elapsed <= burst.duration else { continue }
                        let progress = elapsed / burst.duration
                        let fade = pow(max(0.0, 1.0 - progress), 1.35)

                        let origin = burst.useAbsolutePoint
                            ? burst.originNormalized
                            : CGPoint(
                                x: size.width * burst.originNormalized.x,
                                y: size.height * burst.originNormalized.y
                            )

                        for seed in burst.seeds {
                            if seed.isRingWave {
                                let radius = CGFloat(14.0 + seed.speed * elapsed * 1.15)
                                let ringRect = CGRect(
                                    x: origin.x - radius,
                                    y: origin.y - radius,
                                    width: radius * 2,
                                    height: radius * 2
                                )
                                var ringCtx = context
                                ringCtx.opacity = fade * 0.65
                                ringCtx.stroke(
                                    Path(ellipseIn: ringRect),
                                    with: .color(seed.color),
                                    lineWidth: CGFloat(max(1.0, seed.size * (1.0 - progress * 0.7)))
                                )
                            } else {
                                let drag = 1.0 - 0.28 * progress
                                let vx = cos(seed.angle) * seed.speed * drag
                                let vy = sin(seed.angle) * seed.speed * drag
                                let px = origin.x + CGFloat(vx * elapsed)
                                let py = origin.y + CGFloat(vy * elapsed + 0.5 * seed.gravity * elapsed * elapsed)
                                let currentSize = CGFloat(seed.size * (0.45 + 0.55 * (1.0 - progress)))

                                var pCtx = context
                                pCtx.opacity = fade
                                pCtx.translateBy(x: px, y: py)
                                if seed.isRibbon {
                                    pCtx.rotate(by: .radians(seed.spinSpeed * elapsed))
                                    let rect = CGRect(
                                        x: -currentSize * 0.85,
                                        y: -currentSize * 0.42,
                                        width: currentSize * 1.7,
                                        height: currentSize * 0.84
                                    )
                                    pCtx.fill(
                                        Path(roundedRect: rect, cornerRadius: 2),
                                        with: .color(seed.color)
                                    )
                                } else {
                                    let rect = CGRect(
                                        x: -currentSize * 0.5,
                                        y: -currentSize * 0.5,
                                        width: currentSize,
                                        height: currentSize
                                    )
                                    pCtx.fill(Path(ellipseIn: rect), with: .color(seed.color))
                                }
                            }
                        }
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

// MARK: - 3A 街机质感立体层叠按键样式（高光顶棱 + 物理下压行程 + 弹性回馈）

struct ArcadeTactile3DButtonStyle: ButtonStyle {
    let baseColor: Color
    var secondaryColor: Color? = nil
    var cornerRadius: CGFloat = 18
    var depthLip: CGFloat = 4.0

    func makeBody(configuration: Configuration) -> some View {
        let isPressed = configuration.isPressed
        let travel = isPressed ? depthLip * 0.78 : 0.0
        let endColor = secondaryColor ?? baseColor

        configuration.label
            .background(
                ZStack {
                    // 底部立体底座唇边
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(endColor.opacity(0.62))
                        .overlay(
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .fill(Color.black.opacity(0.26))
                        )
                        .offset(y: depthLip)

                    // 顶部主按键面 + 镜面顶棱高光
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [baseColor, endColor],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [
                                            Color.white.opacity(0.55),
                                            Color.white.opacity(0.14),
                                            Color.black.opacity(0.15)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: 1.2
                                )
                        )
                        .offset(y: travel)
                }
            )
            .offset(y: travel * 0.35)
            .scaleEffect(isPressed ? 0.975 : 1.0)
            .shadow(color: baseColor.opacity(isPressed ? 0.16 : 0.32), radius: isPressed ? 5 : 12, y: isPressed ? 2 : 7)
            .animation(.spring(response: 0.20, dampingFraction: 0.68), value: isPressed)
    }
}

// MARK: - 3A 舞台环境聚光灯背景（兼容浅色 App Store 通透模式与深色沉浸模式）

struct ArcadeStageBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme
    let game: MiniGameKind

    var body: some View {
        ZStack {
            NordicCanvasBackground()

            GeometryReader { geo in
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    game.tintColor.opacity(colorScheme == .dark ? 0.24 : 0.14),
                                    Color.clear
                                ],
                                center: .center,
                                startRadius: 10,
                                endRadius: max(220, geo.size.width * 0.72)
                            )
                        )
                        .frame(width: geo.size.width * 1.2, height: geo.size.width * 1.2)
                        .position(x: geo.size.width * 0.2, y: 60)

                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    game.secondaryTintColor.opacity(colorScheme == .dark ? 0.20 : 0.11),
                                    Color.clear
                                ],
                                center: .center,
                                startRadius: 10,
                                endRadius: max(200, geo.size.width * 0.68)
                            )
                        )
                        .frame(width: geo.size.width * 1.1, height: geo.size.width * 1.1)
                        .position(x: geo.size.width * 0.85, y: geo.size.height * 0.82)
                }
            }
            .ignoresSafeArea()
        }
        .accessibilityHidden(true)
    }
}

// MARK: - 3A 博物馆级画框照片展示卡（带高光内切斜角、微投影与可选元数据胶囊）

struct ArcadePhotoShowcaseCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let stub: AssetStub
    @ObservedObject var library: PhotoLibraryService
    var badgeText: String? = nil
    var badgeColor: Color = PPTheme.accentBlue
    var cornerRadius: CGFloat = 24

    @State private var image: UIImage?
    @State private var reqID: PHImageRequestID?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(
                    colorScheme == .dark
                        ? Color(red: 0.08, green: 0.09, blue: 0.12)
                        : Color(red: 0.94, green: 0.95, blue: 0.98)
                )

            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .transition(.opacity)
            } else {
                ProgressView()
                    .tint(badgeColor)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(colorScheme == .dark ? 0.24 : 0.85),
                            Color.primary.opacity(0.08)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.2
                )
        )
        .overlay(alignment: .topLeading) {
            HStack(spacing: 6) {
                Image(systemName: stub.mediaKind.systemIcon)
                    .font(.caption2.weight(.bold))
                Text(stub.formattedCreationDate)
                    .font(.caption2.weight(.semibold))
            }
            .foregroundColor(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.ultraThinMaterial, in: Capsule())
            .environment(\.colorScheme, .dark)
            .padding(12)
        }
        .overlay(alignment: .topTrailing) {
            if let badgeText {
                Text(badgeText)
                    .font(.caption2.weight(.bold).monospacedDigit())
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(badgeColor.opacity(0.92), in: Capsule())
                    .shadow(color: badgeColor.opacity(0.35), radius: 6, y: 2)
                    .padding(12)
            }
        }
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.42 : 0.10),
            radius: 16,
            y: 8
        )
        .task(id: stub.id) {
            library.cancelImageRequest(reqID)
            image = nil
            reqID = library.requestProgressiveImage(for: stub.id) { loaded, _ in
                guard let loaded else { return }
                withAnimation(.easeOut(duration: 0.16)) {
                    self.image = loaded
                }
            }
        }
        .onDisappear {
            library.cancelImageRequest(reqID)
            reqID = nil
        }
    }
}
