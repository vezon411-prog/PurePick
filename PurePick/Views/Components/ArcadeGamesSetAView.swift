import SwiftUI
import Photos

// MARK: - ① 命运金币 · 24K 浮雕双面抛物线物理硬币

struct ArcadeCoinTossGameView: View {
    let stub: AssetStub
    let estimatedBytes: Int64
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var vfx: ArcadeVFXController
    let onCommit: (_ keep: Bool, _ pending: Bool, _ favorite: Bool) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var flipDegrees: Double = 0
    @State private var coinHeightOffset: CGFloat = 0
    @State private var coinApexScale: CGFloat = 1.0
    @State private var shadowScale: CGFloat = 1.0
    @State private var sheenPhase: CGFloat = -0.8
    @State private var isFlipping: Bool = false
    @State private var resultKeep: Bool? = nil
    @State private var flipTask: Task<Void, Never>? = nil

    /// 根据当前 3D X 轴翻转角度实时判断朝向镜头的是正面（留）还是背面（删）
    private var isShowingFrontFace: Bool {
        cos(flipDegrees * .pi / 180.0) >= 0
    }

    var body: some View {
        VStack(spacing: 14) {
            ArcadePhotoShowcaseCard(
                stub: stub,
                library: library,
                badgeText: ByteFormatterUtil.format(bytes: estimatedBytes),
                badgeColor: MiniGameKind.coinToss.tintColor
            )

            VStack(spacing: 14) {
                // 3D 抛物线舞台底座 + 动态接触阴影 + PBR 浮雕金币
                ZStack {
                    // 台面环境聚光与动态接触阴影
                    Ellipse()
                        .fill(
                            RadialGradient(
                                colors: [Color.black.opacity(0.34), Color.clear],
                                center: .center,
                                startRadius: 4,
                                endRadius: 52
                            )
                        )
                        .frame(width: 98, height: 22)
                        .scaleEffect(shadowScale)
                        .opacity(Double(0.25 + 0.75 * shadowScale))
                        .offset(y: 46)

                    Button {
                        launchCoinToss()
                    } label: {
                        PBRReliefMedallionView(
                            isFrontKeepFace: isShowingFrontFace,
                            sheenPhase: sheenPhase,
                            hasLanded: resultKeep != nil && !isFlipping
                        )
                        .frame(width: 102, height: 102)
                        .scaleEffect(coinApexScale)
                        .rotation3DEffect(
                            .degrees(flipDegrees),
                            axis: (x: 1.0, y: 0.14, z: 0.0),
                            perspective: 0.45
                        )
                        .offset(y: coinHeightOffset)
                    }
                    .buttonStyle(.plain)
                    .disabled(isFlipping)
                    .gesture(
                        DragGesture(minimumDistance: 16)
                            .onEnded { val in
                                if val.translation.height < -18 && !isFlipping {
                                    launchCoinToss()
                                }
                            }
                    )
                    .accessibilityIdentifier("coin_toss_trigger_btn")
                    .accessibilityLabel(isFlipping ? "硬币翻转中" : "点击或上滑抛起命运金币")
                }
                .frame(height: 120)

                if let res = resultKeep {
                    VStack(spacing: 10) {
                        HStack(spacing: 6) {
                            Image(systemName: res ? "sun.max.fill" : "sparkles")
                                .foregroundColor(res ? PPTheme.keepGreen : PPTheme.deleteRed)
                            Text(res ? "金币正面朝上 · 天意建议【保留珍藏】" : "金币背面朝上 · 天意建议【放入待删】")
                                .font(.subheadline.weight(.bold))
                                .foregroundColor(res ? PPTheme.keepGreen : PPTheme.deleteRed)
                        }

                        Text("硬币落定这一秒——你是松了一口气，还是想反悔？")
                            .font(.caption2)
                            .foregroundColor(PPTheme.textSecondary)

                        HStack(spacing: 12) {
                            Button {
                                ArcadeAudioHapticEngine.shared.playDecisionOutcome(keep: !res)
                                vfx.emit(!res ? .emeraldSparks : .crimsonSparks, at: CGPoint(x: 0.28, y: 0.85), intensity: 18)
                                onCommit(!res, false, false)
                            } label: {
                                Text(res ? "逆天改命 · 删掉" : "不舍得 · 我要留下")
                                    .font(.footnote.weight(.bold))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity, minHeight: 48)
                            }
                            .buttonStyle(
                                ArcadeTactile3DButtonStyle(
                                    baseColor: res ? PPTheme.deleteRed : PPTheme.keepGreen,
                                    cornerRadius: 15
                                )
                            )

                            Button {
                                ArcadeAudioHapticEngine.shared.playDecisionOutcome(keep: res)
                                vfx.emit(res ? .emeraldSparks : .crimsonSparks, at: CGPoint(x: 0.72, y: 0.85), intensity: 20)
                                onCommit(res, false, false)
                            } label: {
                                Text("顺从天意 · 执行！")
                                    .font(.footnote.weight(.bold))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity, minHeight: 48)
                            }
                            .buttonStyle(
                                ArcadeTactile3DButtonStyle(
                                    baseColor: PPTheme.accentBlue,
                                    secondaryColor: Color(red: 0.10, green: 0.38, blue: 0.92),
                                    cornerRadius: 15
                                )
                            )
                            .accessibilityIdentifier("coin_confirm_btn")
                        }
                    }
                    .transition(.scale(scale: 0.95).combined(with: .opacity))
                } else {
                    Text(isFlipping ? "硬币正在空中高速翻转…" : "点击或向上轻弹 24K 浮雕金币，让直觉浮出水面")
                        .font(.caption.weight(.medium))
                        .foregroundColor(PPTheme.textSecondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frostedGlassCard(cornerRadius: 24)
            .layoutPriority(1)
        }
        .onChange(of: stub.id) { _ in
            flipTask?.cancel()
            isFlipping = false
            resultKeep = nil
            coinHeightOffset = 0
            coinApexScale = 1.0
            shadowScale = 1.0
            flipDegrees = 0
        }
        .onDisappear {
            flipTask?.cancel()
        }
    }

    private func launchCoinToss() {
        guard !isFlipping else { return }
        flipTask?.cancel()
        isFlipping = true
        resultKeep = nil
        sheenPhase = -0.8
        ArcadeAudioHapticEngine.shared.playCoinLaunch()

        let nextKeep = Bool.random()

        if reduceMotion {
            flipDegrees = nextKeep ? 0 : 180
            resultKeep = nextKeep
            isFlipping = false
            ArcadeAudioHapticEngine.shared.playCoinLand(isKeep: nextKeep)
            return
        }

        // 计算精确终点角度：正面落在 360° 整数倍，背面落在 360°*k + 180°，物理朝向 100% 真实对应结果
        let currentBase = (floor(flipDegrees / 360.0) + 1.0) * 360.0
        let targetDegrees = currentBase + 1440.0 + (nextKeep ? 0.0 : 180.0)
        let startDegrees = flipDegrees
        let totalDuration: Double = 0.62

        flipTask = Task { @MainActor in
            let startTime = Date().timeIntervalSinceReferenceDate
            while !Task.isCancelled {
                let elapsed = Date().timeIntervalSinceReferenceDate - startTime
                let t = min(1.0, elapsed / totalDuration)
                // 真实重力抛物线 h(t) = 4*t*(1-t)
                let parabola = 4.0 * t * (1.0 - t)
                let easedRot = 1.0 - pow(1.0 - t, 2.15)

                flipDegrees = startDegrees + (targetDegrees - startDegrees) * easedRot
                coinHeightOffset = CGFloat(-92.0 * parabola)
                coinApexScale = CGFloat(1.0 + 0.22 * parabola)
                shadowScale = CGFloat(1.0 - 0.58 * parabola)

                if t >= 1.0 { break }
                try? await Task.sleep(nanoseconds: 16_000_000)
            }
            guard !Task.isCancelled else { return }

            coinHeightOffset = 0
            coinApexScale = 1.0
            shadowScale = 1.0
            ArcadeAudioHapticEngine.shared.playCoinLand(isKeep: nextKeep)
            vfx.emit(.goldSparks, at: CGPoint(x: 0.5, y: 0.68), intensity: 28)

            withAnimation(.easeInOut(duration: 0.55)) {
                sheenPhase = 1.1
            }
            withAnimation(PPTheme.springSnappy) {
                resultKeep = nextKeep
                isFlipping = false
            }
        }
    }
}

/// 24K 黄金 / 玫瑰钛金双面 CNC 滚花浮雕纪念币渲染视图
private struct PBRReliefMedallionView: View {
    let isFrontKeepFace: Bool
    let sheenPhase: CGFloat
    let hasLanded: Bool

    var body: some View {
        ZStack {
            // 外圈金属底盘 + 滚花齿纹
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = min(size.width, size.height) / 2
                let outerRect = CGRect(x: 0, y: 0, width: size.width, height: size.height)

                let rimColors: [Color] = isFrontKeepFace
                    ? [
                        Color(red: 1.00, green: 0.93, blue: 0.58),
                        Color(red: 0.94, green: 0.68, blue: 0.14),
                        Color(red: 0.68, green: 0.42, blue: 0.04),
                        Color(red: 0.98, green: 0.84, blue: 0.36)
                    ]
                    : [
                        Color(red: 1.00, green: 0.78, blue: 0.74),
                        Color(red: 0.86, green: 0.34, blue: 0.32),
                        Color(red: 0.52, green: 0.14, blue: 0.18),
                        Color(red: 0.95, green: 0.58, blue: 0.52)
                    ]

                context.fill(
                    Path(ellipseIn: outerRect),
                    with: .linearGradient(
                        Gradient(colors: rimColors),
                        startPoint: .zero,
                        endPoint: CGPoint(x: size.width, y: size.height)
                    )
                )

                // 36 道精密钱币滚花边齿
                for i in 0..<36 {
                    let angle = (Double(i) / 36.0) * 2.0 * .pi
                    let p1 = CGPoint(
                        x: center.x + CGFloat(cos(angle)) * (radius - 6.5),
                        y: center.y + CGFloat(sin(angle)) * (radius - 6.5)
                    )
                    let p2 = CGPoint(
                        x: center.x + CGFloat(cos(angle)) * (radius - 1.5),
                        y: center.y + CGFloat(sin(angle)) * (radius - 1.5)
                    )
                    var notch = Path()
                    notch.move(to: p1)
                    notch.addLine(to: p2)
                    context.stroke(notch, with: .color(.white.opacity(0.45)), lineWidth: 1.4)
                }

                // 内凹浮雕盘面
                let innerRect = outerRect.insetBy(dx: 9, dy: 9)
                let innerColors: [Color] = isFrontKeepFace
                    ? [Color(red: 0.84, green: 0.56, blue: 0.08), Color(red: 0.99, green: 0.82, blue: 0.28)]
                    : [Color(red: 0.68, green: 0.20, blue: 0.22), Color(red: 0.94, green: 0.44, blue: 0.38)]
                context.fill(
                    Path(ellipseIn: innerRect),
                    with: .linearGradient(
                        Gradient(colors: innerColors),
                        startPoint: CGPoint(x: 9, y: 9),
                        endPoint: CGPoint(x: size.width - 9, y: size.height - 9)
                    )
                )
                context.stroke(
                    Path(ellipseIn: innerRect),
                    with: .color(.white.opacity(0.65)),
                    lineWidth: 1.2
                )
            }

            // 正背面中心浮雕纹章（背面做 Y 轴镜像补偿，使 180° X 轴翻转后文字完全正向不倒置！）
            VStack(spacing: 2) {
                Image(systemName: isFrontKeepFace ? "crown.fill" : "flame.fill")
                    .font(.headline.weight(.black))
                    .foregroundColor(.white.opacity(0.95))
                Text(isFrontKeepFace ? "留" : "断")
                    .font(.title2.weight(.black))
                    .foregroundColor(.white)
                Text(isFrontKeepFace ? "KEEP" : "DROP")
                    .font(.caption2.weight(.heavy))
                    .foregroundColor(.white.opacity(0.85))
            }
            .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
            .scaleEffect(x: 1.0, y: isFrontKeepFace ? 1.0 : -1.0)

            // 动态扫光高光带
            Circle()
                .fill(
                    LinearGradient(
                        colors: [.clear, .white.opacity(hasLanded ? 0.52 : 0.24), .clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .offset(x: sheenPhase * 95)
                .clipShape(Circle())
        }
        .shadow(
            color: (isFrontKeepFace ? Color.orange : PPTheme.deleteRed).opacity(0.38),
            radius: 14,
            y: 6
        )
    }
}

// MARK: - ② 星芒转轮 · 精密棘轮撞针物理大转盘

struct ArcadeLuckyWheelGameView: View {
    let stub: AssetStub
    let estimatedBytes: Int64
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var vfx: ArcadeVFXController
    let onCommit: (_ keep: Bool, _ pending: Bool, _ favorite: Bool) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct WheelSlice {
        let label: String
        let shortTag: String
        let icon: String
        let colorA: Color
        let colorB: Color
    }

    private let slices: [WheelSlice] = [
        WheelSlice(label: "保留珍藏", shortTag: "保留", icon: "checkmark.seal.fill", colorA: Color(red: 0.14, green: 0.78, blue: 0.46), colorB: Color(red: 0.06, green: 0.56, blue: 0.34)),
        WheelSlice(label: "放入待删", shortTag: "待删", icon: "trash.fill", colorA: Color(red: 0.96, green: 0.28, blue: 0.30), colorB: Color(red: 0.72, green: 0.14, blue: 0.20)),
        WheelSlice(label: "先放待定", shortTag: "待定", icon: "hourglass", colorA: Color(red: 0.38, green: 0.36, blue: 0.95), colorB: Color(red: 0.24, green: 0.20, blue: 0.72)),
        WheelSlice(label: "保留并收藏", shortTag: "收藏", icon: "heart.fill", colorA: Color(red: 0.96, green: 0.26, blue: 0.60), colorB: Color(red: 0.72, green: 0.12, blue: 0.44)),
        WheelSlice(label: "放入待删", shortTag: "待删", icon: "trash.fill", colorA: Color(red: 0.98, green: 0.50, blue: 0.14), colorB: Color(red: 0.78, green: 0.30, blue: 0.06)),
        WheelSlice(label: "幸运保留", shortTag: "保留", icon: "sparkles", colorA: Color(red: 0.12, green: 0.58, blue: 0.98), colorB: Color(red: 0.08, green: 0.36, blue: 0.78))
    ]

    @State private var wheelDegrees: Double = 0
    @State private var clapperAngle: Double = 0
    @State private var isSpinning: Bool = false
    @State private var landedIndex: Int? = nil
    @State private var spinTask: Task<Void, Never>? = nil

    var body: some View {
        VStack(spacing: 12) {
            ArcadePhotoShowcaseCard(
                stub: stub,
                library: library,
                badgeText: ByteFormatterUtil.format(bytes: estimatedBytes),
                badgeColor: MiniGameKind.luckyWheel.tintColor
            )

            VStack(spacing: 12) {
                ZStack(alignment: .top) {
                    // 精密珐琅金属转盘主体
                    ZStack {
                        EnamelWheelCanvasView(slicesCount: slices.count)
                            .frame(width: 196, height: 196)
                            .overlay {
                                ForEach(0..<slices.count, id: \.self) { idx in
                                    VStack(spacing: 2) {
                                        Image(systemName: slices[idx].icon)
                                            .font(.caption.weight(.bold))
                                        Text(slices[idx].shortTag)
                                            .font(.caption2.weight(.heavy))
                                    }
                                    .foregroundColor(.white)
                                    .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                                    .offset(y: -60)
                                    .rotationEffect(.degrees(Double(idx) * 60.0))
                                }
                            }
                            .rotationEffect(.degrees(wheelDegrees))
                            .gesture(
                                DragGesture(minimumDistance: 14)
                                    .onEnded { val in
                                        let speed = hypot(val.predictedEndTranslation.width, val.predictedEndTranslation.height)
                                        if speed > 30 && !isSpinning {
                                            triggerPhysicalSpin(extraTurns: min(7, max(4, Int(speed / 120.0) + 3)))
                                        }
                                    }
                            )

                        // 中心宝石启动轴承按钮
                        Button {
                            triggerPhysicalSpin(extraTurns: 5)
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: [Color(red: 1.0, green: 0.90, blue: 0.48), Color(red: 0.86, green: 0.56, blue: 0.10)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .frame(width: 58, height: 58)
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: [PPTheme.accentBlue, Color(red: 0.36, green: 0.22, blue: 0.90)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .frame(width: 48, height: 48)
                                Text(isSpinning ? "飞转" : "启动")
                                    .font(.caption.weight(.black))
                                    .foregroundColor(.white)
                            }
                            .shadow(color: .black.opacity(0.32), radius: 6, y: 3)
                        }
                        .buttonStyle(.plain)
                        .disabled(isSpinning)
                        .accessibilityIdentifier("wheel_spin_trigger_btn")
                    }

                    // 12 点钟方向真实弹簧棘轮撞针
                    WheelClapperPointer()
                        .frame(width: 28, height: 34)
                        .rotationEffect(.degrees(clapperAngle), anchor: .top)
                        .offset(y: -10)
                }
                .padding(.top, 6)

                if let idx = landedIndex {
                    let chosen = slices[idx]
                    VStack(spacing: 10) {
                        HStack(spacing: 6) {
                            Image(systemName: chosen.icon)
                                .foregroundColor(chosen.colorA)
                            Text("指针命中：【\(chosen.label)】")
                                .font(.subheadline.weight(.bold))
                                .foregroundColor(PPTheme.textPrimary)
                        }

                        HStack(spacing: 10) {
                            Button {
                                ArcadeAudioHapticEngine.shared.playDecisionOutcome(keep: true)
                                vfx.emit(.emeraldSparks, at: CGPoint(x: 0.28, y: 0.88), intensity: 16)
                                onCommit(true, false, false)
                            } label: {
                                Text("改选保留")
                                    .font(.caption.weight(.bold))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(ArcadeTactile3DButtonStyle(baseColor: PPTheme.keepGreen, cornerRadius: 14))

                            Button {
                                executeSliceOutcome(idx)
                            } label: {
                                Text("按转盘结果执行！")
                                    .font(.caption.weight(.bold))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(
                                ArcadeTactile3DButtonStyle(
                                    baseColor: PPTheme.accentBlue,
                                    secondaryColor: Color(red: 0.36, green: 0.22, blue: 0.90),
                                    cornerRadius: 14
                                )
                            )
                            .accessibilityIdentifier("wheel_confirm_btn")
                        }
                    }
                    .transition(.scale(scale: 0.95).combined(with: .opacity))
                } else {
                    Text(isSpinning ? "棘轮拨片碰撞减速中…" : "拨动转盘边缘或点击中心“启动”，听棘轮咔哒开奖")
                        .font(.caption.weight(.medium))
                        .foregroundColor(PPTheme.textSecondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frostedGlassCard(cornerRadius: 24)
            .layoutPriority(1)
        }
        .onChange(of: stub.id) { _ in
            spinTask?.cancel()
            isSpinning = false
            landedIndex = nil
            clapperAngle = 0
        }
        .onDisappear {
            spinTask?.cancel()
        }
    }

    private func triggerPhysicalSpin(extraTurns: Int) {
        guard !isSpinning else { return }
        spinTask?.cancel()
        isSpinning = true
        landedIndex = nil

        let chosen = Int.random(in: 0..<slices.count)
        // 扇区 idx 中心在 12 点钟方向对应转盘旋转角 mod 360 == (360 - idx * 60) % 360
        let desiredMod = Double((360 - chosen * 60) % 360) + Double.random(in: -14.0...14.0)
        let currentBase = (floor(wheelDegrees / 360.0) + 1.0) * 360.0
        let targetDegrees = currentBase + Double(extraTurns) * 360.0 + desiredMod

        if reduceMotion {
            wheelDegrees = targetDegrees
            landedIndex = chosen
            isSpinning = false
            ArcadeAudioHapticEngine.shared.playWheelJackpot()
            return
        }

        let startDegrees = wheelDegrees
        let duration: Double = 1.45
        var lastPegSlot = Int(floor((startDegrees + 30.0) / 60.0))

        spinTask = Task { @MainActor in
            let startTime = Date().timeIntervalSinceReferenceDate
            while !Task.isCancelled {
                let elapsed = Date().timeIntervalSinceReferenceDate - startTime
                let t = min(1.0, elapsed / duration)
                // 真实阻尼飞轮三次减速度曲线
                let eased = 1.0 - pow(1.0 - t, 3.2)
                let currentAngle = startDegrees + (targetDegrees - startDegrees) * eased
                wheelDegrees = currentAngle

                let currentPegSlot = Int(floor((currentAngle + 30.0) / 60.0))
                if currentPegSlot != lastPegSlot {
                    lastPegSlot = currentPegSlot
                    let normSpeed = max(0.15, 1.0 - t)
                    ArcadeAudioHapticEngine.shared.playWheelPegDetent(normalizedSpeed: normSpeed)
                    withAnimation(.spring(response: 0.10, dampingFraction: 0.45)) {
                        clapperAngle = -24.0 * normSpeed - 6.0
                    }
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 55_000_000)
                        withAnimation(.spring(response: 0.16, dampingFraction: 0.55)) {
                            clapperAngle = 0
                        }
                    }
                }

                if t >= 1.0 { break }
                try? await Task.sleep(nanoseconds: 16_000_000)
            }
            guard !Task.isCancelled else { return }

            clapperAngle = 0
            ArcadeAudioHapticEngine.shared.playWheelJackpot()
            vfx.emit(.goldSparks, at: CGPoint(x: 0.5, y: 0.64), intensity: 26)
            withAnimation(PPTheme.springSnappy) {
                landedIndex = chosen
                isSpinning = false
            }
        }
    }

    private func executeSliceOutcome(_ idx: Int) {
        switch idx {
        case 0, 5:
            ArcadeAudioHapticEngine.shared.playDecisionOutcome(keep: true)
            vfx.emit(.emeraldSparks, at: CGPoint(x: 0.5, y: 0.7), intensity: 20)
            onCommit(true, false, false)
        case 1, 4:
            ArcadeAudioHapticEngine.shared.playDecisionOutcome(keep: false)
            vfx.emit(.crimsonSparks, at: CGPoint(x: 0.5, y: 0.7), intensity: 20)
            onCommit(false, false, false)
        case 2:
            HapticEngine.shared.iceboxFrozen()
            onCommit(false, true, false)
        case 3:
            ArcadeAudioHapticEngine.shared.playVictoryFanfare()
            vfx.emit(.goldSparks, at: CGPoint(x: 0.5, y: 0.7), intensity: 24)
            onCommit(true, false, true)
        default:
            onCommit(true, false, false)
        }
    }
}

private struct EnamelWheelCanvasView: View {
    let slicesCount: Int

    private let sectorGradients: [(Color, Color)] = [
        (Color(red: 0.14, green: 0.78, blue: 0.46), Color(red: 0.06, green: 0.52, blue: 0.30)),
        (Color(red: 0.96, green: 0.28, blue: 0.30), Color(red: 0.70, green: 0.12, blue: 0.18)),
        (Color(red: 0.38, green: 0.36, blue: 0.95), Color(red: 0.22, green: 0.18, blue: 0.68)),
        (Color(red: 0.96, green: 0.26, blue: 0.60), Color(red: 0.68, green: 0.10, blue: 0.42)),
        (Color(red: 0.98, green: 0.50, blue: 0.14), Color(red: 0.74, green: 0.28, blue: 0.04)),
        (Color(red: 0.12, green: 0.58, blue: 0.98), Color(red: 0.06, green: 0.34, blue: 0.74))
    ]

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let outerR = min(size.width, size.height) / 2
            let innerR = outerR - 10.0

            // 黄铜拉丝金属外框
            let outerRect = CGRect(x: 0, y: 0, width: size.width, height: size.height)
            context.fill(
                Path(ellipseIn: outerRect),
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 1.0, green: 0.90, blue: 0.54),
                        Color(red: 0.76, green: 0.50, blue: 0.10),
                        Color(red: 0.96, green: 0.80, blue: 0.36)
                    ]),
                    startPoint: .zero,
                    endPoint: CGPoint(x: size.width, y: size.height)
                )
            )

            // 6 枚珐琅扇区（扇区 0 中心对准 -90° 顶部指针）
            let stepDeg = 360.0 / Double(max(1, slicesCount))
            for i in 0..<slicesCount {
                let startDeg = -90.0 - stepDeg / 2.0 + Double(i) * stepDeg
                let endDeg = startDeg + stepDeg
                var sector = Path()
                sector.move(to: center)
                sector.addArc(
                    center: center,
                    radius: innerR,
                    startAngle: .degrees(startDeg),
                    endAngle: .degrees(endDeg),
                    clockwise: false
                )
                sector.closeSubpath()

                let pair = sectorGradients[i % sectorGradients.count]
                context.fill(
                    sector,
                    with: .radialGradient(
                        Gradient(colors: [pair.0, pair.1]),
                        center: center,
                        startRadius: 16,
                        endRadius: innerR
                    )
                )
                context.stroke(
                    sector,
                    with: .color(Color(red: 1.0, green: 0.92, blue: 0.65).opacity(0.85)),
                    lineWidth: 1.6
                )
            }

            // 12 颗外圈撞针金属铆钉
            for p in 0..<12 {
                let deg = -90.0 - stepDeg / 2.0 + Double(p) * 30.0
                let rad = deg * .pi / 180.0
                let px = center.x + CGFloat(cos(rad)) * (outerR - 5.0)
                let py = center.y + CGFloat(sin(rad)) * (outerR - 5.0)
                let pinRect = CGRect(x: px - 3.0, y: py - 3.0, width: 6.0, height: 6.0)
                context.fill(Path(ellipseIn: pinRect), with: .color(.white))
            }
        }
        .shadow(color: .black.opacity(0.24), radius: 14, y: 6)
    }
}

private struct WheelClapperPointer: View {
    var body: some View {
        ZStack(alignment: .top) {
            Image(systemName: "arrowtriangle.down.fill")
                .font(.title2.weight(.black))
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color(red: 1.0, green: 0.88, blue: 0.36), PPTheme.deleteRed],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .shadow(color: .black.opacity(0.35), radius: 3, y: 2)
            Circle()
                .fill(Color.white)
                .frame(width: 7, height: 7)
                .offset(y: 3)
        }
    }
}

// MARK: - ③ 极速神经 · 3 秒霓虹激光环绕倒计时快选

struct ArcadeThreeSecGutGameView: View {
    let stub: AssetStub
    let estimatedBytes: Int64
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var vfx: ArcadeVFXController
    let onCommit: (_ keep: Bool, _ pending: Bool, _ favorite: Bool) -> Void

    @State private var timeLeft: Double = 3.0
    @State private var streak: Int = 0
    @State private var dragOffset: CGSize = .zero
    @State private var timeoutNotice: String? = nil
    @State private var countdownTask: Task<Void, Never>? = nil

    private var fuseProgress: CGFloat {
        CGFloat(max(0.0, min(1.0, timeLeft / 3.0)))
    }

    private var laserColor: Color {
        if timeLeft > 1.9 { return Color(red: 0.12, green: 0.78, blue: 0.98) }
        if timeLeft > 1.0 { return Color(red: 1.0, green: 0.62, blue: 0.10) }
        return Color(red: 1.0, green: 0.22, blue: 0.26)
    }

    var body: some View {
        VStack(spacing: 14) {
            // 顶部连击倍率与精密毫秒表 HUD
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: streak >= 3 ? "flame.circle.fill" : "flame.fill")
                        .symbolRenderingMode(.multicolor)
                        .foregroundColor(PPTheme.warmOrange)
                    Text(streak >= 5 ? "暴走连击 x\(streak)" : "直觉连击 x\(streak)")
                        .font(.subheadline.weight(.heavy))
                        .foregroundColor(streak >= 3 ? PPTheme.warmOrange : PPTheme.textPrimary)
                        .numericRollTransition()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(PPTheme.warmOrange.opacity(0.14), in: Capsule())

                Spacer()

                HStack(spacing: 5) {
                    Image(systemName: "timer")
                        .font(.caption.weight(.bold))
                    Text(String(format: "%.1fs", max(0, timeLeft)))
                        .font(.headline.monospacedDigit().weight(.black))
                        .numericRollTransition()
                }
                .foregroundColor(laserColor)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frostedGlassCard(cornerRadius: 18)

            if let notice = timeoutNotice {
                Text(notice)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(PPTheme.pendingIndigo)
                    .transition(.opacity)
            }

            // 环绕式霓虹激光引信画框（支持左右快滑 + 按钮双模式）
            ZStack {
                ArcadePhotoShowcaseCard(
                    stub: stub,
                    library: library,
                    badgeText: ByteFormatterUtil.format(bytes: estimatedBytes),
                    badgeColor: laserColor
                )

                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .trim(from: 0, to: fuseProgress)
                    .stroke(
                        laserColor,
                        style: StrokeStyle(lineWidth: 4.5, lineCap: .round)
                    )
                    .shadow(color: laserColor.opacity(0.65), radius: 8)
            }
            .offset(x: dragOffset.width * 0.85, y: dragOffset.height * 0.2)
            .rotationEffect(.degrees(Double(dragOffset.width / 24.0)))
            .gesture(
                DragGesture(minimumDistance: 12)
                    .onChanged { val in
                        dragOffset = val.translation
                    }
                    .onEnded { val in
                        if val.translation.width > 75 || val.predictedEndTranslation.width > 160 {
                            dragOffset = .zero
                            fireGutChoice(keep: true)
                        } else if val.translation.width < -75 || val.predictedEndTranslation.width < -160 {
                            dragOffset = .zero
                            fireGutChoice(keep: false)
                        } else {
                            withAnimation(PPTheme.springSnappy) {
                                dragOffset = .zero
                            }
                        }
                    }
            )

            HStack(spacing: 14) {
                Button {
                    fireGutChoice(keep: false)
                } label: {
                    Label("直觉淘汰", systemImage: "trash.fill")
                        .font(.body.weight(.heavy))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 54)
                }
                .buttonStyle(
                    ArcadeTactile3DButtonStyle(
                        baseColor: PPTheme.deleteRed,
                        secondaryColor: Color(red: 0.76, green: 0.14, blue: 0.20),
                        cornerRadius: 18
                    )
                )

                Button {
                    fireGutChoice(keep: true)
                } label: {
                    Label("直觉保留", systemImage: "bolt.heart.fill")
                        .font(.body.weight(.heavy))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 54)
                }
                .buttonStyle(
                    ArcadeTactile3DButtonStyle(
                        baseColor: PPTheme.keepGreen,
                        secondaryColor: Color(red: 0.08, green: 0.60, blue: 0.34),
                        cornerRadius: 18
                    )
                )
            }
        }
        .onAppear {
            restartTimer()
        }
        .onChange(of: stub.id) { _ in
            restartTimer()
        }
        .onDisappear {
            countdownTask?.cancel()
        }
    }

    private func fireGutChoice(keep: Bool) {
        countdownTask?.cancel()
        timeoutNotice = nil
        streak += 1
        ArcadeAudioHapticEngine.shared.playDecisionOutcome(keep: keep)
        vfx.emit(
            keep ? .emeraldSparks : .crimsonSparks,
            at: CGPoint(x: keep ? 0.75 : 0.25, y: 0.85),
            intensity: min(32, 16 + streak * 2)
        )
        onCommit(keep, false, false)
    }

    private func restartTimer() {
        countdownTask?.cancel()
        timeLeft = 3.0
        var ticked2 = false
        var ticked1 = false

        countdownTask = Task { @MainActor in
            while timeLeft > 0.05 && !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 100_000_000)
                if Task.isCancelled { return }
                withAnimation(.linear(duration: 0.1)) {
                    timeLeft = max(0, timeLeft - 0.1)
                }
                if !ticked2 && timeLeft <= 2.05 {
                    ticked2 = true
                    ArcadeAudioHapticEngine.shared.playCountdownTick(urgent: false)
                }
                if !ticked1 && timeLeft <= 1.05 {
                    ticked1 = true
                    ArcadeAudioHapticEngine.shared.playCountdownTick(urgent: true)
                }
            }
            guard !Task.isCancelled else { return }
            streak = 0
            timeoutNotice = "犹豫超过 3 秒，上一张已安全晶封至“待定”"
            HapticEngine.shared.iceboxFrozen()
            onCommit(false, true, false)
        }
    }
}

// MARK: - ④ 巅峰杯 · 八强晋级树对战舞台

struct ArcadeTournamentGameView: View {
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var ledger: DecisionLedgerStore
    @ObservedObject var vfx: ArcadeVFXController
    var onDecisionsRecorded: ((Int) -> Void)? = nil

    @State private var roundPool: [AssetStub] = []
    @State private var winners: [AssetStub] = []
    @State private var pairIndex: Int = 0
    @State private var initialBracketSize: Int = 8
    @State private var champion: AssetStub? = nil
    @State private var isChampionFavorited: Bool = false

    private var stageLabel: String {
        if roundPool.count >= 8 { return "八强晋级赛 · 第 \(pairIndex / 2 + 1)/4 场" }
        if roundPool.count >= 4 { return "半决赛 · 第 \(pairIndex / 2 + 1)/2 场" }
        return "🏆 巅峰总决赛 · 决出唯一冠军"
    }

    var body: some View {
        Group {
            if let champ = champion {
                championCeremonyView(champ: champ)
            } else if pairIndex + 1 < roundPool.count {
                let topStub = roundPool[pairIndex]
                let bottomStub = roundPool[pairIndex + 1]

                VStack(spacing: 10) {
                    // 赛事晋级树进度条 HUD
                    TournamentBracketHeaderBar(
                        stageTitle: stageLabel,
                        currentRoundCount: roundPool.count,
                        initialSize: initialBracketSize
                    )

                    // 上方选手卡
                    Button {
                        crownMatchWinner(winner: topStub, loser: bottomStub, keepBoth: false, tapTop: true)
                    } label: {
                        ZStack(alignment: .bottom) {
                            ArcadePhotoShowcaseCard(
                                stub: topStub,
                                library: library,
                                badgeText: "A 选手",
                                badgeColor: PPTheme.accentBlue,
                                cornerRadius: 20
                            )
                            Label("点击晋级下一轮", systemImage: "crown.fill")
                                .font(.caption.weight(.heavy))
                                .foregroundColor(.white)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 7)
                                .background(PPTheme.accentBlue.opacity(0.92), in: Capsule())
                                .shadow(color: PPTheme.accentBlue.opacity(0.4), radius: 6, y: 2)
                                .padding(.bottom, 10)
                        }
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 20))

                    // 中央电光 VS 徽章 + 双留通道
                    HStack(spacing: 12) {
                        ZStack {
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [Color(red: 1.0, green: 0.76, blue: 0.16), Color(red: 0.96, green: 0.34, blue: 0.18)],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: 58, height: 28)
                            Text("VS")
                                .font(.caption.weight(.black))
                                .foregroundColor(.white)
                        }
                        .shadow(color: .orange.opacity(0.35), radius: 6, y: 2)

                        Button {
                            crownMatchWinner(winner: topStub, loser: bottomStub, keepBoth: true, tapTop: true)
                        } label: {
                            Text("两张都神仙（全保留，A 晋级）")
                                .font(.caption.weight(.bold))
                                .foregroundColor(PPTheme.keepGreen)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 32)
                                .background(PPTheme.keepGreen.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 16))
                    }

                    // 下方选手卡
                    Button {
                        crownMatchWinner(winner: bottomStub, loser: topStub, keepBoth: false, tapTop: false)
                    } label: {
                        ZStack(alignment: .bottom) {
                            ArcadePhotoShowcaseCard(
                                stub: bottomStub,
                                library: library,
                                badgeText: "B 选手",
                                badgeColor: PPTheme.keepGreen,
                                cornerRadius: 20
                            )
                            Label("点击晋级下一轮", systemImage: "crown.fill")
                                .font(.caption.weight(.heavy))
                                .foregroundColor(.white)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 7)
                                .background(PPTheme.keepGreen.opacity(0.92), in: Capsule())
                                .shadow(color: PPTheme.keepGreen.opacity(0.4), radius: 6, y: 2)
                                .padding(.bottom, 10)
                        }
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 20))
                }
            } else {
                VStack(spacing: 14) {
                    Spacer()
                    Image(systemName: "trophy.circle.fill")
                        .font(.largeTitle)
                        .foregroundColor(PPTheme.accentBlue)
                    Text("未整理照片不足 2 张，无法开启淘汰赛")
                        .font(.headline)
                        .foregroundColor(PPTheme.textPrimary)
                    Spacer()
                }
            }
        }
        .onAppear {
            startTournament()
        }
    }

    private func championCeremonyView(champ: AssetStub) -> some View {
        VStack(spacing: 16) {
            HStack(spacing: 8) {
                Image(systemName: "trophy.fill")
                    .font(.title2)
                    .foregroundColor(Color(red: 1.0, green: 0.76, blue: 0.14))
                Text("巅峰总冠军诞生！")
                    .font(.title3.weight(.black))
                    .foregroundColor(PPTheme.textPrimary)
            }
            .padding(.top, 4)

            ArcadePhotoShowcaseCard(
                stub: champ,
                library: library,
                badgeText: "🏆 CHAMPION",
                badgeColor: Color(red: 0.94, green: 0.66, blue: 0.08)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color(red: 1.0, green: 0.90, blue: 0.45),
                                Color(red: 0.92, green: 0.60, blue: 0.08),
                                Color(red: 1.0, green: 0.86, blue: 0.36)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 3.0
                    )
            )

            Text("冠军照片已为您保留；本轮落败的照片已安全放入“待删清单”。")
                .font(.caption)
                .foregroundColor(PPTheme.textSecondary)
                .multilineTextAlignment(.center)

            HStack(spacing: 12) {
                Button {
                    Task {
                        let fav = await library.toggleFavorite(for: champ.id)
                        isChampionFavorited = fav
                        if fav {
                            ArcadeAudioHapticEngine.shared.playWheelJackpot()
                            vfx.emit(.goldSparks, at: CGPoint(x: 0.3, y: 0.85), intensity: 22)
                        }
                    }
                } label: {
                    Label(isChampionFavorited ? "已加冕系统收藏" : "加冕红心收藏", systemImage: isChampionFavorited ? "heart.fill" : "heart")
                        .font(.footnote.weight(.bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(
                    ArcadeTactile3DButtonStyle(
                        baseColor: Color(red: 0.96, green: 0.26, blue: 0.54),
                        cornerRadius: 16
                    )
                )

                Button {
                    startTournament()
                } label: {
                    Label("开启下一届大赛", systemImage: "sparkles")
                        .font(.footnote.weight(.bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(
                    ArcadeTactile3DButtonStyle(
                        baseColor: PPTheme.accentBlue,
                        secondaryColor: Color(red: 0.36, green: 0.22, blue: 0.90),
                        cornerRadius: 16
                    )
                )
            }
        }
    }

    private func startTournament() {
        let candidates = library.allStubs.filter { ledger.isUnreviewed($0.id) }.shuffled()
        let size = candidates.count >= 8 ? 8 : (candidates.count >= 4 ? 4 : (candidates.count >= 2 ? 2 : 0))
        guard size >= 2 else {
            roundPool = []
            champion = nil
            return
        }
        initialBracketSize = size
        roundPool = Array(candidates.prefix(size))
        winners = []
        pairIndex = 0
        champion = nil
        isChampionFavorited = false
    }

    private func crownMatchWinner(winner: AssetStub, loser: AssetStub, keepBoth: Bool, tapTop: Bool) {
        if keepBoth {
            ledger.markKept(loser.id, recordUndo: true)
        } else {
            let bytes = library.asset(for: loser.id).map { AssetXRayAnalyzer.quickEstimatedBytes(for: $0) } ?? 1_200_000
            ledger.stageForTrash(loser.id, estimatedBytes: bytes, sourceTag: "照片八强淘汰赛", recordUndo: true)
        }
        onDecisionsRecorded?(1)

        vfx.emit(.goldSparks, at: CGPoint(x: 0.5, y: tapTop ? 0.30 : 0.76), intensity: 22)
        winners.append(winner)

        if pairIndex + 2 < roundPool.count {
            ArcadeAudioHapticEngine.shared.playDecisionOutcome(keep: true)
            withAnimation(PPTheme.springSmooth) {
                pairIndex += 2
            }
        } else if winners.count >= 2 {
            ArcadeAudioHapticEngine.shared.playWheelJackpot()
            withAnimation(PPTheme.springSmooth) {
                roundPool = winners
                winners = []
                pairIndex = 0
            }
        } else if let finalChamp = winners.first {
            ledger.markKept(finalChamp.id, recordUndo: true)
            onDecisionsRecorded?(1)
            isChampionFavorited = finalChamp.isFavorite
            ArcadeAudioHapticEngine.shared.playVictoryFanfare()
            vfx.emit(.confettiCelebrate, at: CGPoint(x: 0.5, y: 0.45))
            withAnimation(PPTheme.springSmooth) {
                champion = finalChamp
            }
        }
    }
}

private struct TournamentBracketHeaderBar: View {
    let stageTitle: String
    let currentRoundCount: Int
    let initialSize: Int

    var body: some View {
        HStack {
            Text(stageTitle)
                .font(.footnote.weight(.heavy))
                .foregroundColor(PPTheme.textPrimary)

            Spacer()

            HStack(spacing: 5) {
                if initialSize >= 8 {
                    bracketStepDot(title: "8强", active: currentRoundCount == 8, passed: currentRoundCount < 8)
                }
                if initialSize >= 4 {
                    bracketStepDot(title: "4强", active: currentRoundCount == 4, passed: currentRoundCount < 4)
                }
                bracketStepDot(title: "决赛", active: currentRoundCount == 2, passed: false)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frostedGlassCard(cornerRadius: 16)
    }

    private func bracketStepDot(title: String, active: Bool, passed: Bool) -> some View {
        Text(title)
            .font(.caption2.weight(.bold))
            .foregroundColor(active ? .white : (passed ? PPTheme.keepGreen : PPTheme.textMuted))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                active
                    ? PPTheme.accentBlue
                    : (passed ? PPTheme.keepGreen.opacity(0.14) : Color.primary.opacity(0.06)),
                in: Capsule()
            )
    }
}

// MARK: - ⑤ 流光秘盒 · 真自由手势全息金属箔刮刮卡（Canvas destinationOut 实时擦除）

struct ArcadeScratchCardGameView: View {
    let stub: AssetStub
    let estimatedBytes: Int64
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var vfx: ArcadeVFXController
    let onCommit: (_ keep: Bool, _ pending: Bool, _ favorite: Bool) -> Void

    @State private var strokes: [[CGPoint]] = []
    @State private var activeStroke: [CGPoint] = []
    @State private var coveredCells: Set<Int> = []
    @State private var isFullyRevealed: Bool = false

    private var scratchPercent: Int {
        if isFullyRevealed { return 100 }
        return min(100, Int((Double(coveredCells.count) / 64.0) * 100.0))
    }

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                ArcadePhotoShowcaseCard(
                    stub: stub,
                    library: library,
                    badgeText: "记忆盲盒 · \(scratchPercent)%",
                    badgeColor: MiniGameKind.scratchBlindBox.tintColor
                )

                if !isFullyRevealed {
                    GeometryReader { geo in
                        HolographicScratchFoilCanvas(
                            strokes: strokes,
                            activeStroke: activeStroke
                        )
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { val in
                                    let pt = val.location
                                    activeStroke.append(pt)
                                    markScratchedCells(at: pt, in: geo.size)
                                    ArcadeAudioHapticEngine.shared.playFoilScratchGrain()

                                    if activeStroke.count % 3 == 1 {
                                        let normX = max(0.05, min(0.95, pt.x / max(1, geo.size.width)))
                                        let normY = max(0.05, min(0.95, pt.y / max(1, geo.size.height)))
                                        vfx.emit(.foilShavings, at: CGPoint(x: normX, y: normY * 0.72 + 0.08), intensity: 6)
                                    }
                                }
                                .onEnded { _ in
                                    if !activeStroke.isEmpty {
                                        strokes.append(activeStroke)
                                        activeStroke = []
                                    }
                                    if coveredCells.count >= 34 && !isFullyRevealed {
                                        revealAllFoil()
                                    }
                                }
                        )
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .transition(.opacity)
                }
            }

            HStack {
                Label(
                    isFullyRevealed ? "全息涂层已完全揭晓 ✨" : "已刮开 \(scratchPercent)%（刮满过半自动全开）",
                    systemImage: "wand.and.stars"
                )
                .font(.caption.weight(.bold))
                .foregroundColor(isFullyRevealed ? PPTheme.keepGreen : PPTheme.textSecondary)

                Spacer()

                if !isFullyRevealed {
                    Button {
                        revealAllFoil()
                    } label: {
                        Text("一键揭膜")
                            .font(.caption.weight(.bold))
                            .foregroundColor(MiniGameKind.scratchBlindBox.tintColor)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(MiniGameKind.scratchBlindBox.tintColor.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 14))
                }
            }
            .padding(.horizontal, 4)

            HStack(spacing: 12) {
                Button {
                    ArcadeAudioHapticEngine.shared.playDecisionOutcome(keep: false)
                    vfx.emit(.crimsonSparks, at: CGPoint(x: 0.25, y: 0.88), intensity: 18)
                    onCommit(false, false, false)
                } label: {
                    Label("毫无印象 · 放待删", systemImage: "trash.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(
                    ArcadeTactile3DButtonStyle(
                        baseColor: PPTheme.deleteRed,
                        secondaryColor: Color(red: 0.74, green: 0.14, blue: 0.22),
                        cornerRadius: 16
                    )
                )

                Button {
                    ArcadeAudioHapticEngine.shared.playDecisionOutcome(keep: true)
                    vfx.emit(.emeraldSparks, at: CGPoint(x: 0.75, y: 0.88), intensity: 20)
                    onCommit(true, false, false)
                } label: {
                    Label("珍贵回忆 · 保留", systemImage: "sparkles")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(
                    ArcadeTactile3DButtonStyle(
                        baseColor: PPTheme.keepGreen,
                        secondaryColor: Color(red: 0.08, green: 0.60, blue: 0.36),
                        cornerRadius: 16
                    )
                )
            }
        }
        .onChange(of: stub.id) { _ in
            strokes = []
            activeStroke = []
            coveredCells = []
            isFullyRevealed = false
        }
    }

    private func markScratchedCells(at pt: CGPoint, in size: CGSize) {
        guard size.width > 10, size.height > 10 else { return }
        let gridN = 8
        let cellW = size.width / CGFloat(gridN)
        let cellH = size.height / CGFloat(gridN)
        let radius: CGFloat = 26.0

        let minCol = max(0, Int((pt.x - radius) / cellW))
        let maxCol = min(gridN - 1, Int((pt.x + radius) / cellW))
        let minRow = max(0, Int((pt.y - radius) / cellH))
        let maxRow = min(gridN - 1, Int((pt.y + radius) / cellH))

        guard minCol <= maxCol, minRow <= maxRow else { return }
        for r in minRow...maxRow {
            for c in minCol...maxCol {
                coveredCells.insert(r * gridN + c)
            }
        }
    }

    private func revealAllFoil() {
        ArcadeAudioHapticEngine.shared.playWheelJackpot()
        vfx.emit(.goldSparks, at: CGPoint(x: 0.5, y: 0.45), intensity: 24)
        withAnimation(.easeOut(duration: 0.28)) {
            isFullyRevealed = true
        }
    }
}

private struct HolographicScratchFoilCanvas: View {
    let strokes: [[CGPoint]]
    let activeStroke: [CGPoint]

    var body: some View {
        Canvas { context, size in
            context.drawLayer { layer in
                let fullRect = CGRect(origin: .zero, size: size)

                // 1. 全息拉丝银紫镭射金属涂层底色
                layer.fill(
                    Path(fullRect),
                    with: .linearGradient(
                        Gradient(colors: [
                            Color(red: 0.76, green: 0.79, blue: 0.88),
                            Color(red: 0.90, green: 0.84, blue: 0.98),
                            Color(red: 0.68, green: 0.76, blue: 0.92),
                            Color(red: 0.88, green: 0.91, blue: 0.96),
                            Color(red: 0.72, green: 0.68, blue: 0.88)
                        ]),
                        startPoint: .zero,
                        endPoint: CGPoint(x: size.width, y: size.height)
                    )
                )

                // 2. 精密斜向镭射金属拉丝纹理
                let step: CGFloat = 18
                var x: CGFloat = -size.height
                while x < size.width + size.height {
                    var line = Path()
                    line.move(to: CGPoint(x: x, y: 0))
                    line.addLine(to: CGPoint(x: x + size.height * 0.65, y: size.height))
                    layer.stroke(line, with: .color(.white.opacity(0.24)), lineWidth: 1.5)
                    x += step
                }

                // 3. 中央盲盒火漆浮雕提示印章
                if strokes.isEmpty && activeStroke.isEmpty {
                    let badgeRect = CGRect(
                        x: size.width / 2 - 108,
                        y: size.height / 2 - 34,
                        width: 216,
                        height: 68
                    )
                    layer.fill(
                        Path(roundedRect: badgeRect, cornerRadius: 20),
                        with: .color(Color.black.opacity(0.28))
                    )
                    layer.stroke(
                        Path(roundedRect: badgeRect, cornerRadius: 20),
                        with: .color(Color.white.opacity(0.55)),
                        lineWidth: 1.2
                    )
                    layer.draw(
                        Text("✨ 指尖自由滑动刮开涂层")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(.white),
                        at: CGPoint(x: size.width / 2, y: size.height / 2)
                    )
                }

                // 4. destinationOut 实时笔刷擦除路径（指尖滑到哪里，真实刮穿到哪里！）
                layer.blendMode = .destinationOut
                let strokeStyle = StrokeStyle(lineWidth: 48, lineCap: .round, lineJoin: .round)

                for pathPoints in strokes {
                    drawBrushPath(pathPoints, in: &layer, style: strokeStyle)
                }
                if !activeStroke.isEmpty {
                    drawBrushPath(activeStroke, in: &layer, style: strokeStyle)
                }
            }
        }
    }

    private func drawBrushPath(
        _ points: [CGPoint],
        in layer: inout GraphicsContext,
        style: StrokeStyle
    ) {
        guard let first = points.first else { return }
        if points.count == 1 {
            let dot = CGRect(x: first.x - 24, y: first.y - 24, width: 48, height: 48)
            layer.fill(Path(ellipseIn: dot), with: .color(.black))
            return
        }
        var p = Path()
        p.move(to: first)
        for pt in points.dropFirst() {
            p.addLine(to: pt)
        }
        layer.stroke(p, with: .color(.black), style: style)
    }
}
