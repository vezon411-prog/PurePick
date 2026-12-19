import SwiftUI
import Photos

// MARK: - ⑥ 远航铝箱 · 拉丝铝旅行箱与拍立得卡槽甄选

struct ArcadeIslandSuitcaseGameView: View {
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var ledger: DecisionLedgerStore
    @ObservedObject var vfx: ArcadeVFXController
    var onDecisionsRecorded: ((Int) -> Void)? = nil

    @State private var batchSix: [AssetStub] = []
    @State private var packedOrderedIDs: [String] = []
    @State private var latchLockedAnim: Bool = false

    private var maxSlots: Int {
        min(3, max(1, batchSix.count))
    }

    var body: some View {
        Group {
            if !batchSix.isEmpty {
                VStack(spacing: 12) {
                    // 顶部拉丝铝高定旅行箱 + 3 个丝绒拍立得内槽
                    BrushedAluminumTrunkHeader(
                        packedIDs: packedOrderedIDs,
                        maxSlots: maxSlots,
                        latchClosed: latchLockedAnim,
                        library: library,
                        onUnpack: { id in
                            ArcadeAudioHapticEngine.shared.playSuitcaseLatch(isLockingTrunk: false)
                            withAnimation(PPTheme.springSnappy) {
                                packedOrderedIDs.removeAll { $0 == id }
                            }
                        },
                        onKeepAllSix: {
                            let count = batchSix.count
                            for item in batchSix {
                                ledger.markKept(item.id, recordUndo: true)
                            }
                            onDecisionsRecorded?(count)
                            ArcadeAudioHapticEngine.shared.playWheelJackpot()
                            vfx.emit(.emeraldSparks, at: CGPoint(x: 0.5, y: 0.25), intensity: 22)
                            dealNextSix()
                        }
                    )

                    // 桌面 6 张微倾角拍立得相纸阵列
                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 10),
                            GridItem(.flexible(), spacing: 10),
                            GridItem(.flexible(), spacing: 10)
                        ],
                        spacing: 10
                    ) {
                        ForEach(Array(batchSix.enumerated()), id: \.element.id) { index, item in
                            let slotIndex = packedOrderedIDs.firstIndex(of: item.id)
                            let isPacked = (slotIndex != nil)
                            let tiltAngle: Double = (index % 2 == 0) ? -1.6 : 1.6

                            Button {
                                togglePackPhoto(item.id)
                            } label: {
                                PolaroidPrintCell(
                                    stub: item,
                                    slotNumber: slotIndex.map { $0 + 1 },
                                    library: library
                                )
                                .rotationEffect(.degrees(isPacked ? 0 : tiltAngle))
                                .scaleEffect(isPacked ? 0.96 : 1.0)
                            }
                            .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 14))
                        }
                    }

                    Spacer(minLength: 0)

                    Button {
                        sealAndDepartSuitcase()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: latchLockedAnim ? "lock.fill" : "suitcase.rolling.fill")
                            Text("锁箱启航 · 带走 \(packedOrderedIDs.count) 张（其余 \(max(0, batchSix.count - packedOrderedIDs.count)) 张入待删）")
                                .font(.subheadline.weight(.heavy))
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 54)
                    }
                    .buttonStyle(
                        ArcadeTactile3DButtonStyle(
                            baseColor: MiniGameKind.islandSuitcase.tintColor,
                            secondaryColor: MiniGameKind.islandSuitcase.secondaryTintColor,
                            cornerRadius: 18
                        )
                    )
                }
            } else {
                ArcadeEmptyPoolNotice()
            }
        }
        .onAppear {
            dealNextSix()
        }
    }

    private func togglePackPhoto(_ id: String) {
        if let idx = packedOrderedIDs.firstIndex(of: id) {
            ArcadeAudioHapticEngine.shared.playSuitcaseLatch(isLockingTrunk: false)
            withAnimation(PPTheme.springSnappy) {
                packedOrderedIDs.remove(at: idx)
            }
        } else if packedOrderedIDs.count < maxSlots {
            ArcadeAudioHapticEngine.shared.playSuitcaseLatch(isLockingTrunk: false)
            vfx.emit(.goldSparks, at: CGPoint(x: 0.5, y: 0.22), intensity: 14)
            withAnimation(PPTheme.springSnappy) {
                packedOrderedIDs.append(id)
            }
        } else {
            HapticEngine.shared.iceboxFrozen()
        }
    }

    private func sealAndDepartSuitcase() {
        ArcadeAudioHapticEngine.shared.playSuitcaseLatch(isLockingTrunk: true)
        vfx.emit(.goldSparks, at: CGPoint(x: 0.5, y: 0.24), intensity: 26)
        withAnimation(.spring(response: 0.22, dampingFraction: 0.65)) {
            latchLockedAnim = true
        }

        let packedSet = Set(packedOrderedIDs)
        let processedCount = batchSix.count
        for item in batchSix {
            if packedSet.contains(item.id) {
                ledger.markKept(item.id, recordUndo: true)
            } else {
                let bytes = library.asset(for: item.id).map { AssetXRayAnalyzer.quickEstimatedBytes(for: $0) } ?? 1_200_000
                ledger.stageForTrash(item.id, estimatedBytes: bytes, sourceTag: "孤岛行李箱甄选", recordUndo: true)
            }
        }
        onDecisionsRecorded?(processedCount)

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 220_000_000)
            latchLockedAnim = false
            dealNextSix()
        }
    }

    private func dealNextSix() {
        let remaining = library.allStubs.filter { ledger.isUnreviewed($0.id) }.shuffled()
        withAnimation(PPTheme.springSmooth) {
            batchSix = Array(remaining.prefix(6))
            packedOrderedIDs = []
        }
    }
}

private struct BrushedAluminumTrunkHeader: View {
    @Environment(\.colorScheme) private var colorScheme
    let packedIDs: [String]
    let maxSlots: Int
    let latchClosed: Bool
    @ObservedObject var library: PhotoLibraryService
    let onUnpack: (String) -> Void
    let onKeepAllSix: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: latchClosed ? "lock.shield.fill" : "suitcase.fill")
                        .foregroundColor(MiniGameKind.islandSuitcase.tintColor)
                    Text("铝镁登岛箱舱位 \(packedIDs.count) / \(maxSlots)")
                        .font(.subheadline.weight(.heavy))
                        .foregroundColor(PPTheme.textPrimary)
                        .numericRollTransition()
                }
                Spacer()
                Button("6 张全留") {
                    onKeepAllSix()
                }
                .font(.caption.weight(.bold))
                .foregroundColor(PPTheme.keepGreen)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(PPTheme.keepGreen.opacity(0.14), in: Capsule())
            }

            // 3 枚内凹丝绒行李舱插槽 + 经典横向加强筋
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: colorScheme == .dark
                                ? [Color(white: 0.20), Color(white: 0.13), Color(white: 0.18)]
                                : [Color(white: 0.90), Color(white: 0.83), Color(white: 0.88)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        VStack(spacing: 16) {
                            Rectangle().fill(Color.white.opacity(0.22)).frame(height: 1.5)
                            Rectangle().fill(Color.white.opacity(0.22)).frame(height: 1.5)
                        }
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.45), lineWidth: 1.2)
                    )

                HStack(spacing: 12) {
                    ForEach(0..<maxSlots, id: \.self) { slot in
                        if slot < packedIDs.count {
                            let id = packedIDs[slot]
                            Button {
                                onUnpack(id)
                            } label: {
                                ZStack(alignment: .topTrailing) {
                                    AsyncThumbnailSquare(assetID: id, library: library, size: 64)
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.caption)
                                        .foregroundColor(.white)
                                        .background(Circle().fill(Color.black.opacity(0.5)))
                                        .offset(x: 4, y: -4)
                                }
                            }
                            .buttonStyle(.plain)
                            .transition(.scale.combined(with: .opacity))
                        } else {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(
                                    Color.primary.opacity(0.22),
                                    style: StrokeStyle(lineWidth: 1.4, dash: [5, 4])
                                )
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(Color.black.opacity(colorScheme == .dark ? 0.25 : 0.05))
                                )
                                .frame(width: 64, height: 64)
                                .overlay(
                                    VStack(spacing: 2) {
                                        Image(systemName: "plus")
                                            .font(.caption.weight(.bold))
                                        Text("舱位 \(slot + 1)")
                                            .font(.caption2)
                                    }
                                    .foregroundColor(PPTheme.textMuted)
                                )
                        }
                    }
                }
                .padding(.vertical, 10)
            }
            .frame(height: 86)
        }
        .padding(14)
        .frostedGlassCard(cornerRadius: 22)
    }
}

private struct PolaroidPrintCell: View {
    @Environment(\.colorScheme) private var colorScheme
    let stub: AssetStub
    let slotNumber: Int?
    @ObservedObject var library: PhotoLibraryService

    var body: some View {
        let isPacked = (slotNumber != nil)
        GeometryReader { geo in
            let photoSide = max(40, geo.size.width - 12)
            VStack(spacing: 4) {
                ZStack(alignment: .topTrailing) {
                    AsyncThumbnailSquare(assetID: stub.id, library: library, size: photoSide)

                    if let num = slotNumber {
                        Text("已入舱 #\(num)")
                            .font(.caption2.weight(.black))
                            .foregroundColor(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(MiniGameKind.islandSuitcase.tintColor, in: Capsule())
                            .padding(5)
                    }
                }

                Text(isPacked ? "✓ 带上孤岛" : "点按装入箱")
                    .font(.caption2.weight(.bold))
                    .foregroundColor(isPacked ? MiniGameKind.islandSuitcase.tintColor : PPTheme.textSecondary)
                    .lineLimit(1)
            }
            .padding(6)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(colorScheme == .dark ? Color(white: 0.16) : Color.white)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        isPacked ? MiniGameKind.islandSuitcase.tintColor : Color.primary.opacity(0.08),
                        lineWidth: isPacked ? 2.5 : 0.8
                    )
            )
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.10), radius: 6, y: 3)
        }
        .aspectRatio(0.78, contentMode: .fit)
    }
}

// MARK: - ⑦ 虹彩水泡 · 光学薄膜干涉肥皂泡与爆裂水花

struct ArcadeBubblePopGameView: View {
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var ledger: DecisionLedgerStore
    @ObservedObject var vfx: ArcadeVFXController
    var onDecisionsRecorded: ((Int) -> Void)? = nil

    @State private var batchSix: [AssetStub] = []
    @State private var poppedIDs: Set<String> = []

    var body: some View {
        Group {
            if !batchSix.isEmpty {
                VStack(spacing: 14) {
                    HStack {
                        Label(
                            "戳破不想要的肥皂泡（已戳破 \(poppedIDs.count) 颗）",
                            systemImage: "bubbles.and.sparkles.fill"
                        )
                        .font(.footnote.weight(.heavy))
                        .foregroundColor(PPTheme.textPrimary)
                        .numericRollTransition()

                        Spacer()

                        if !poppedIDs.isEmpty {
                            Button("全部吹回") {
                                ArcadeAudioHapticEngine.shared.playDecisionOutcome(keep: true)
                                withAnimation(PPTheme.springSnappy) {
                                    poppedIDs.removeAll()
                                }
                            }
                            .font(.caption.weight(.bold))
                            .foregroundColor(PPTheme.accentBlue)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .frostedGlassCard(cornerRadius: 18)

                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 16),
                            GridItem(.flexible(), spacing: 16)
                        ],
                        spacing: 14
                    ) {
                        ForEach(Array(batchSix.enumerated()), id: \.element.id) { index, item in
                            let isPopped = poppedIDs.contains(item.id)
                            let colX: CGFloat = (index % 2 == 0) ? 0.28 : 0.72
                            let rowY: CGFloat = 0.26 + CGFloat(index / 2) * 0.22

                            Button {
                                toggleBubble(item: item, emitAt: CGPoint(x: colX, y: rowY), index: index)
                            } label: {
                                IridescentSoapBubbleCell(
                                    assetID: item.id,
                                    isPopped: isPopped,
                                    floatOffset: (index % 2 == 0) ? -4 : 4,
                                    library: library
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Spacer(minLength: 0)

                    Button {
                        commitBubbleRound()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "sparkles")
                            Text("封存未破美照（戳破的 \(poppedIDs.count) 张放待删）")
                                .font(.body.weight(.heavy))
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 54)
                    }
                    .buttonStyle(
                        ArcadeTactile3DButtonStyle(
                            baseColor: MiniGameKind.bubblePop.tintColor,
                            secondaryColor: MiniGameKind.bubblePop.secondaryTintColor,
                            cornerRadius: 18
                        )
                    )
                }
            } else {
                ArcadeEmptyPoolNotice()
            }
        }
        .onAppear {
            dealBubbles()
        }
    }

    private func toggleBubble(item: AssetStub, emitAt: CGPoint, index: Int) {
        if poppedIDs.contains(item.id) {
            ArcadeAudioHapticEngine.shared.playDecisionOutcome(keep: true)
            withAnimation(.spring(response: 0.30, dampingFraction: 0.62)) {
                poppedIDs.remove(item.id)
            }
        } else {
            let pitch = Float(0.92 + Double(index % 4) * 0.08)
            ArcadeAudioHapticEngine.shared.playBubblePop(pitchJitter: pitch)
            vfx.emit(.bubbleDroplets, at: emitAt)
            withAnimation(.spring(response: 0.24, dampingFraction: 0.58)) {
                _ = poppedIDs.insert(item.id)
            }
        }
    }

    private func commitBubbleRound() {
        let processedCount = batchSix.count
        for item in batchSix {
            if poppedIDs.contains(item.id) {
                let bytes = library.asset(for: item.id).map { AssetXRayAnalyzer.quickEstimatedBytes(for: $0) } ?? 1_200_000
                ledger.stageForTrash(item.id, estimatedBytes: bytes, sourceTag: "解压戳泡泡", recordUndo: true)
            } else {
                ledger.markKept(item.id, recordUndo: true)
            }
        }
        onDecisionsRecorded?(processedCount)
        ArcadeAudioHapticEngine.shared.playWheelJackpot()
        vfx.emit(.emeraldSparks, at: CGPoint(x: 0.5, y: 0.85), intensity: 22)
        dealBubbles()
    }

    private func dealBubbles() {
        let remaining = library.allStubs.filter { ledger.isUnreviewed($0.id) }.shuffled()
        withAnimation(PPTheme.springSmooth) {
            batchSix = Array(remaining.prefix(6))
            poppedIDs = []
        }
    }
}

/// 具备菲涅耳月牙高光与虹彩薄膜干涉边缘的光学肥皂泡渲染器
private struct IridescentSoapBubbleCell: View {
    let assetID: String
    let isPopped: Bool
    let floatOffset: CGFloat
    @ObservedObject var library: PhotoLibraryService

    var body: some View {
        ZStack {
            if !isPopped {
                ZStack {
                    AsyncThumbnailSquare(assetID: assetID, library: library, size: 132)
                        .clipShape(Circle())

                    // 肥皂泡边缘球面折射暗角与虹彩干涉光晕
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color.clear,
                                    Color.cyan.opacity(0.14),
                                    Color.purple.opacity(0.28),
                                    Color.white.opacity(0.42)
                                ],
                                center: .center,
                                startRadius: 34,
                                endRadius: 68
                            )
                        )
                        .frame(width: 132, height: 132)

                    // 虹彩薄膜干涉光圈
                    Circle()
                        .strokeBorder(
                            AngularGradient(
                                colors: [
                                    Color.cyan.opacity(0.9),
                                    Color.pink.opacity(0.85),
                                    Color.yellow.opacity(0.85),
                                    Color.green.opacity(0.85),
                                    Color.purple.opacity(0.9),
                                    Color.cyan.opacity(0.9)
                                ],
                                center: .center
                            ),
                            lineWidth: 3.2
                        )
                        .frame(width: 134, height: 134)

                    // 左上角菲涅耳弧形镜面高光月牙
                    Ellipse()
                        .fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.82), Color.white.opacity(0.05)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 44, height: 18)
                        .rotationEffect(.degrees(-34))
                        .offset(x: -28, y: -32)

                    // 右下角次级焦散反光点
                    Circle()
                        .fill(Color.cyan.opacity(0.55))
                        .frame(width: 10, height: 10)
                        .blur(radius: 1.5)
                        .offset(x: 34, y: 34)
                }
                .offset(y: floatOffset)
                .shadow(color: Color.cyan.opacity(0.28), radius: 12, y: 6)
                .transition(.scale(scale: 0.4).combined(with: .opacity))
            } else {
                // 破裂后的水雾残影环（点击可重新吹起恢复）
                ZStack {
                    AsyncThumbnailSquare(assetID: assetID, library: library, size: 120)
                        .clipShape(Circle())
                        .opacity(0.20)
                        .scaleEffect(0.86)

                    Circle()
                        .strokeBorder(
                            PPTheme.deleteRed.opacity(0.65),
                            style: StrokeStyle(lineWidth: 2, dash: [6, 5])
                        )
                        .frame(width: 124, height: 124)

                    VStack(spacing: 4) {
                        Image(systemName: "burst.fill")
                            .font(.title3)
                            .foregroundColor(PPTheme.deleteRed)
                        Text("已戳破 · 待删")
                            .font(.caption2.weight(.heavy))
                            .foregroundColor(PPTheme.deleteRed)
                        Text("轻点可吹回")
                            .font(.caption2)
                            .foregroundColor(PPTheme.textSecondary)
                    }
                }
            }
        }
        .frame(width: 138, height: 138)
    }
}

// MARK: - ⑧ 徕卡快门 · 光学旁轴取景器 + 双幕帘机械快门 + 氙气闪光灯

struct ArcadeFlashMemoryGameView: View {
    let stub: AssetStub
    let estimatedBytes: Int64
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var vfx: ArcadeVFXController
    let onCommit: (_ keep: Bool, _ pending: Bool, _ favorite: Bool) -> Void

    @State private var shutterClosed: Bool = false
    @State private var xenonFlashOpacity: Double = 0.0
    @State private var exposureTask: Task<Void, Never>? = nil

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                ArcadePhotoShowcaseCard(
                    stub: stub,
                    library: library,
                    badgeText: "1/1000s · F1.4",
                    badgeColor: MiniGameKind.flashMemory.tintColor
                )

                // 旁轴光学取景器对焦框线 HUD
                RangefinderViewfinderOverlay(isShutterClosed: shutterClosed)

                // 氙气闪光灯爆发白光层
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.white)
                    .opacity(xenonFlashOpacity)
                    .allowsHitTesting(false)

                // 上下双叶片钛合金机械快门幕帘闭合遮罩
                GeometryReader { geo in
                    let halfH = geo.size.height / 2.0 + 2
                    ZStack {
                        VStack(spacing: 0) {
                            ShutterBladeView(isTopBlade: true)
                                .frame(height: halfH)
                                .offset(y: shutterClosed ? 0 : -halfH - 10)

                            Spacer(minLength: 0)

                            ShutterBladeView(isTopBlade: false)
                                .frame(height: halfH)
                                .offset(y: shutterClosed ? 0 : halfH + 10)
                        }

                        if shutterClosed {
                            VStack(spacing: 12) {
                                ZStack {
                                    Circle()
                                        .fill(MiniGameKind.flashMemory.heroGradient)
                                        .frame(width: 62, height: 62)
                                    Image(systemName: "camera.aperture")
                                        .font(.title2.weight(.bold))
                                        .foregroundColor(.white)
                                }
                                .shadow(color: MiniGameKind.flashMemory.tintColor.opacity(0.45), radius: 10)

                                Text("机械快门已闭合")
                                    .font(.headline.weight(.black))
                                    .foregroundColor(.white)

                                Text("闭眼回想刚才 1.2 秒的画面：\n如果脑海里依然鲜活就留，毫无印象就放心删。")
                                    .font(.caption)
                                    .foregroundColor(.white.opacity(0.82))
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 24)

                                Button {
                                    fireMechanicalShutterExposure()
                                } label: {
                                    Label("重按快门 · 再闪一次", systemImage: "bolt.fill")
                                        .font(.caption.weight(.heavy))
                                        .foregroundColor(.black)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 9)
                                        .background(Color(red: 1.0, green: 0.86, blue: 0.32), in: Capsule())
                                }
                                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 18))
                            }
                            .transition(.opacity.combined(with: .scale(scale: 0.94)))
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            }

            HStack(spacing: 12) {
                Button {
                    exposureTask?.cancel()
                    ArcadeAudioHapticEngine.shared.playDecisionOutcome(keep: false)
                    vfx.emit(.crimsonSparks, at: CGPoint(x: 0.25, y: 0.88), intensity: 18)
                    onCommit(false, false, false)
                } label: {
                    Label("转头就忘 · 放待删", systemImage: "trash.fill")
                        .font(.subheadline.weight(.heavy))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 54)
                }
                .buttonStyle(
                    ArcadeTactile3DButtonStyle(
                        baseColor: PPTheme.deleteRed,
                        secondaryColor: Color(red: 0.74, green: 0.14, blue: 0.22),
                        cornerRadius: 18
                    )
                )

                Button {
                    exposureTask?.cancel()
                    ArcadeAudioHapticEngine.shared.playDecisionOutcome(keep: true)
                    vfx.emit(.emeraldSparks, at: CGPoint(x: 0.75, y: 0.88), intensity: 20)
                    onCommit(true, false, false)
                } label: {
                    Label("画面鲜活 · 保留", systemImage: "checkmark.seal.fill")
                        .font(.subheadline.weight(.heavy))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 54)
                }
                .buttonStyle(
                    ArcadeTactile3DButtonStyle(
                        baseColor: PPTheme.keepGreen,
                        secondaryColor: Color(red: 0.08, green: 0.60, blue: 0.36),
                        cornerRadius: 18
                    )
                )
            }
        }
        .onAppear {
            fireMechanicalShutterExposure()
        }
        .onChange(of: stub.id) { _ in
            fireMechanicalShutterExposure()
        }
        .onDisappear {
            exposureTask?.cancel()
        }
    }

    private func fireMechanicalShutterExposure() {
        exposureTask?.cancel()
        ArcadeAudioHapticEngine.shared.playCameraShutter()

        withAnimation(.easeOut(duration: 0.12)) {
            shutterClosed = false
            xenonFlashOpacity = 0.58
        }
        withAnimation(.easeOut(duration: 0.26).delay(0.06)) {
            xenonFlashOpacity = 0.0
        }

        exposureTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            ArcadeAudioHapticEngine.shared.playCameraShutter()
            withAnimation(.spring(response: 0.26, dampingFraction: 0.78)) {
                shutterClosed = true
            }
        }
    }
}

private struct ShutterBladeView: View {
    let isTopBlade: Bool

    var body: some View {
        ZStack(alignment: isTopBlade ? .bottom : .top) {
            LinearGradient(
                colors: [
                    Color(red: 0.11, green: 0.12, blue: 0.15),
                    Color(red: 0.17, green: 0.19, blue: 0.24)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.35), MiniGameKind.flashMemory.tintColor.opacity(0.6)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(height: 1.5)
        }
    }
}

private struct RangefinderViewfinderOverlay: View {
    let isShutterClosed: Bool

    var body: some View {
        Canvas { context, size in
            guard !isShutterClosed else { return }
            let m: CGFloat = 24
            let len: CGFloat = 20
            let strokeColor = Color.white.opacity(0.75)

            // 四角光学对焦框
            let corners: [(CGPoint, CGFloat, CGFloat)] = [
                (CGPoint(x: m, y: m + 36), 1, 1),
                (CGPoint(x: size.width - m, y: m + 36), -1, 1),
                (CGPoint(x: m, y: size.height - m), 1, -1),
                (CGPoint(x: size.width - m, y: size.height - m), -1, -1)
            ]
            for (pt, dx, dy) in corners {
                var p = Path()
                p.move(to: CGPoint(x: pt.x + dx * len, y: pt.y))
                p.addLine(to: pt)
                p.addLine(to: CGPoint(x: pt.x, y: pt.y + dy * len))
                context.stroke(p, with: .color(strokeColor), lineWidth: 2.0)
            }

            // 中央黄斑联动测距十字准星
            let cx = size.width / 2
            let cy = size.height / 2
            let crossRect = CGRect(x: cx - 18, y: cy - 18, width: 36, height: 36)
            context.stroke(Path(ellipseIn: crossRect), with: .color(Color.yellow.opacity(0.75)), lineWidth: 1.2)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - ⑨ 能量拔河 · 双极等离子能量缆绳与弹性回拉张力对抗

struct ArcadeTugOfWarGameView: View {
    let stub: AssetStub
    let estimatedBytes: Int64
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var vfx: ArcadeVFXController
    let onCommit: (_ keep: Bool, _ pending: Bool, _ favorite: Bool) -> Void

    /// -1.0 (冲过左线淘汰) ... 0.0 (中立) ... +1.0 (冲过右线保留)
    @State private var ropePosition: Double = 0.0
    @State private var wavePhase: Double = 0.0
    @State private var shakeX: CGFloat = 0
    @State private var springDecayTask: Task<Void, Never>? = nil

    var body: some View {
        VStack(spacing: 12) {
            ArcadePhotoShowcaseCard(
                stub: stub,
                library: library,
                badgeText: ByteFormatterUtil.format(bytes: estimatedBytes),
                badgeColor: ropePosition >= 0 ? PPTheme.keepGreen : PPTheme.deleteRed
            )
            .offset(x: CGFloat(ropePosition * 28.0) + shakeX)
            .rotationEffect(.degrees(ropePosition * 4.2))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(
                        (ropePosition >= 0 ? PPTheme.keepGreen : PPTheme.deleteRed)
                            .opacity(min(0.85, abs(ropePosition) * 0.9)),
                        lineWidth: 3.0
                    )
            )

            VStack(spacing: 12) {
                HStack {
                    Label("淘汰终点", systemImage: "trash.fill")
                        .font(.caption.weight(.heavy))
                        .foregroundColor(PPTheme.deleteRed)
                    Spacer()
                    Text("快速连击蓄力冲线（自动回弹对抗！）")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(PPTheme.textSecondary)
                    Spacer()
                    Label("保留终点", systemImage: "checkmark.seal.fill")
                        .font(.caption.weight(.heavy))
                        .foregroundColor(PPTheme.keepGreen)
                }

                // 双极等离子缆绳实时正弦振动能量槽
                PlasmaTugCableCanvas(position: ropePosition, wavePhase: wavePhase)
                    .frame(height: 44)

                HStack(spacing: 14) {
                    Button {
                        pullRope(direction: -1.0)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.left.circle.fill")
                            Text("蓄力左拉 · 删")
                        }
                        .font(.subheadline.weight(.black))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 54)
                    }
                    .buttonStyle(
                        ArcadeTactile3DButtonStyle(
                            baseColor: PPTheme.deleteRed,
                            secondaryColor: Color(red: 0.72, green: 0.12, blue: 0.18),
                            cornerRadius: 17
                        )
                    )

                    Button {
                        pullRope(direction: 1.0)
                    } label: {
                        HStack(spacing: 6) {
                            Text("蓄力右拉 · 留")
                            Image(systemName: "arrow.right.circle.fill")
                        }
                        .font(.subheadline.weight(.black))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 54)
                    }
                    .buttonStyle(
                        ArcadeTactile3DButtonStyle(
                            baseColor: PPTheme.keepGreen,
                            secondaryColor: Color(red: 0.06, green: 0.56, blue: 0.32),
                            cornerRadius: 17
                        )
                    )
                }
            }
            .padding(16)
            .frostedGlassCard(cornerRadius: 24)
        }
        .onChange(of: stub.id) { _ in
            springDecayTask?.cancel()
            ropePosition = 0.0
            shakeX = 0
        }
        .onDisappear {
            springDecayTask?.cancel()
        }
    }

    private func pullRope(direction: Double) {
        let step = 0.28 * direction
        let nextPos = max(-1.05, min(1.05, ropePosition + step))
        let tension = min(1.0, abs(nextPos))

        ArcadeAudioHapticEngine.shared.playTugStrike(tensionRatio: tension)
        wavePhase += 1.4

        let knotX = CGFloat(0.5 + nextPos * 0.42)
        vfx.emit(
            direction > 0 ? .emeraldSparks : .crimsonSparks,
            at: CGPoint(x: max(0.08, min(0.92, knotX)), y: 0.76),
            intensity: 14
        )

        withAnimation(.spring(response: 0.16, dampingFraction: 0.52)) {
            ropePosition = nextPos
            shakeX = CGFloat(direction * 5.0)
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 55_000_000)
            withAnimation(.spring(response: 0.18, dampingFraction: 0.6)) {
                shakeX = 0
            }
        }

        if nextPos >= 1.0 {
            springDecayTask?.cancel()
            ArcadeAudioHapticEngine.shared.playVictoryFanfare()
            vfx.emit(.emeraldSparks, at: CGPoint(x: 0.88, y: 0.76), intensity: 28)
            ropePosition = 0
            onCommit(true, false, false)
        } else if nextPos <= -1.0 {
            springDecayTask?.cancel()
            ArcadeAudioHapticEngine.shared.playDecisionOutcome(keep: false)
            vfx.emit(.crimsonSparks, at: CGPoint(x: 0.12, y: 0.76), intensity: 28)
            ropePosition = 0
            onCommit(false, false, false)
        } else {
            ensureSpringResistanceLoop()
        }
    }

    /// 真实拔河中心回拉阻力（一旦回到 0 自动停表休眠，零空闲耗电）
    private func ensureSpringResistanceLoop() {
        guard springDecayTask == nil else { return }
        springDecayTask = Task { @MainActor in
            while !Task.isCancelled && abs(ropePosition) > 0.015 {
                try? await Task.sleep(nanoseconds: 90_000_000)
                if Task.isCancelled { break }
                withAnimation(.linear(duration: 0.09)) {
                    ropePosition *= 0.90
                    wavePhase += 0.45
                }
            }
            if abs(ropePosition) <= 0.015 {
                ropePosition = 0
            }
            springDecayTask = nil
        }
    }
}

private struct PlasmaTugCableCanvas: View {
    let position: Double
    let wavePhase: Double

    var body: some View {
        Canvas { context, size in
            let midY = size.height / 2
            let margin: CGFloat = 18
            let usableW = max(20, size.width - margin * 2)
            let knotX = margin + usableW * CGFloat((position + 1.0) / 2.0)
            let amp = CGFloat(3.0 + abs(position) * 5.5)

            // 两侧终点能量门柱
            let leftGate = CGRect(x: 4, y: midY - 14, width: 8, height: 28)
            let rightGate = CGRect(x: size.width - 12, y: midY - 14, width: 8, height: 28)
            context.fill(Path(roundedRect: leftGate, cornerRadius: 4), with: .color(PPTheme.deleteRed))
            context.fill(Path(roundedRect: rightGate, cornerRadius: 4), with: .color(PPTheme.keepGreen))

            // 左段赤红等离子绳
            var leftCable = Path()
            leftCable.move(to: CGPoint(x: margin, y: midY))
            var x: CGFloat = margin
            while x <= knotX {
                let norm = Double((x - margin) / max(1, knotX - margin))
                let envelope = sin(.pi * norm)
                let y = midY + CGFloat(sin(norm * 14.0 + wavePhase) * envelope) * amp
                leftCable.addLine(to: CGPoint(x: x, y: y))
                x += 4
            }
            context.stroke(leftCable, with: .color(PPTheme.deleteRed), lineWidth: 5.0)

            // 右段翠绿等离子绳
            var rightCable = Path()
            rightCable.move(to: CGPoint(x: knotX, y: midY))
            var rx: CGFloat = knotX
            while rx <= size.width - margin {
                let norm = Double((rx - knotX) / max(1, (size.width - margin) - knotX))
                let envelope = sin(.pi * norm)
                let y = midY + CGFloat(sin(norm * 14.0 - wavePhase) * envelope) * amp
                rightCable.addLine(to: CGPoint(x: rx, y: y))
                rx += 4
            }
            context.stroke(rightCable, with: .color(PPTheme.keepGreen), lineWidth: 5.0)

            // 中央磁暴能量球绳结
            let glowRect = CGRect(x: knotX - 16, y: midY - 16, width: 32, height: 32)
            context.fill(
                Path(ellipseIn: glowRect),
                with: .radialGradient(
                    Gradient(colors: [.white, PPTheme.accentBlue, .clear]),
                    center: CGPoint(x: knotX, y: midY),
                    startRadius: 2,
                    endRadius: 16
                )
            )
            let coreRect = CGRect(x: knotX - 9, y: midY - 9, width: 18, height: 18)
            context.fill(Path(ellipseIn: coreRect), with: .color(.white))
        }
    }
}

// MARK: - ⑩ 聚变核心 · 液态等离子能量舱 50MB+ 空间爆破挑战

struct ArcadeSpaceReactorGameView: View {
    let stub: AssetStub
    let estimatedBytes: Int64
    let collectedBytes: Int64
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var vfx: ArcadeVFXController
    let onCommit: (_ keep: Bool, _ pending: Bool, _ favorite: Bool) -> Void

    @State private var sloshPhase: Double = 0.0
    @State private var milestoneTierBytes: Int64 = 50 * 1024 * 1024

    private var fillRatio: Double {
        min(1.0, Double(collectedBytes) / Double(max(1, milestoneTierBytes)))
    }

    private var massClassTitle: String {
        if estimatedBytes >= 10 * 1024 * 1024 { return "🔥 巨无霸体量" }
        if estimatedBytes >= 3_500_000 { return "⚡ 高能大图" }
        return "💎 精巧帧"
    }

    var body: some View {
        VStack(spacing: 12) {
            // 顶部液态等离子聚变能量舱仪表盘
            LiquidReactorCoreGauge(
                collectedBytes: collectedBytes,
                targetBytes: milestoneTierBytes,
                fillRatio: fillRatio,
                sloshPhase: sloshPhase,
                onUpgradeTier: {
                    ArcadeAudioHapticEngine.shared.playWheelJackpot()
                    withAnimation(PPTheme.springSmooth) {
                        milestoneTierBytes *= 2
                    }
                }
            )

            ArcadePhotoShowcaseCard(
                stub: stub,
                library: library,
                badgeText: "\(massClassTitle) · \(ByteFormatterUtil.format(bytes: estimatedBytes))",
                badgeColor: MiniGameKind.spaceTarget50MB.tintColor
            )

            HStack(spacing: 12) {
                Button {
                    ArcadeAudioHapticEngine.shared.playDecisionOutcome(keep: true)
                    vfx.emit(.emeraldSparks, at: CGPoint(x: 0.25, y: 0.88), intensity: 16)
                    onCommit(true, false, false)
                } label: {
                    Label("舍不得 · 保留", systemImage: "checkmark.shield.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 54)
                }
                .buttonStyle(
                    ArcadeTactile3DButtonStyle(
                        baseColor: Color(uiColor: .systemGray),
                        secondaryColor: Color(uiColor: .systemGray2),
                        cornerRadius: 18
                    )
                )

                Button {
                    absorbIntoReactor()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "bolt.fill")
                        Text("投入能量舱 (+\(ByteFormatterUtil.format(bytes: estimatedBytes)))")
                    }
                    .font(.subheadline.weight(.black))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity, minHeight: 54)
                }
                .buttonStyle(
                    ArcadeTactile3DButtonStyle(
                        baseColor: MiniGameKind.spaceTarget50MB.tintColor,
                        secondaryColor: MiniGameKind.spaceTarget50MB.secondaryTintColor,
                        cornerRadius: 18
                    )
                )
            }
        }
    }

    private func absorbIntoReactor() {
        let nextTotal = collectedBytes + estimatedBytes
        let crossedGoal = (collectedBytes < milestoneTierBytes) && (nextTotal >= milestoneTierBytes)
        let nextRatio = Double(nextTotal) / Double(max(1, milestoneTierBytes))

        withAnimation(.easeOut(duration: 0.45)) {
            sloshPhase += 2.6
        }

        if crossedGoal {
            ArcadeAudioHapticEngine.shared.playVictoryFanfare()
            vfx.emit(.confettiCelebrate, at: CGPoint(x: 0.5, y: 0.25))
        } else {
            ArcadeAudioHapticEngine.shared.playReactorCharge(fillRatio: nextRatio)
            vfx.emit(.reactorOrbs, at: CGPoint(x: 0.65, y: 0.78))
        }

        onCommit(false, false, false)
    }
}

private struct LiquidReactorCoreGauge: View {
    let collectedBytes: Int64
    let targetBytes: Int64
    let fillRatio: Double
    let sloshPhase: Double
    let onUpgradeTier: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            // 圆形液态等离子球形观察窗
            ZStack {
                Canvas { context, size in
                    let r = min(size.width, size.height) / 2
                    let circleRect = CGRect(x: 0, y: 0, width: size.width, height: size.height)
                    let clipPath = Path(ellipseIn: circleRect)

                    context.fill(clipPath, with: .color(Color.black.opacity(0.22)))
                    context.clip(to: clipPath)

                    let waterY = size.height * CGFloat(1.0 - max(0.06, fillRatio))
                    var wave = Path()
                    wave.move(to: CGPoint(x: 0, y: size.height))
                    wave.addLine(to: CGPoint(x: 0, y: waterY))
                    var x: CGFloat = 0
                    while x <= size.width {
                        let norm = Double(x / max(1, size.width))
                        let y = waterY + CGFloat(sin(norm * 2.0 * .pi + sloshPhase)) * 3.5
                        wave.addLine(to: CGPoint(x: x, y: y))
                        x += 3
                    }
                    wave.addLine(to: CGPoint(x: size.width, y: size.height))
                    wave.closeSubpath()

                    context.fill(
                        wave,
                        with: .linearGradient(
                            Gradient(colors: [
                                Color(red: 0.14, green: 0.96, blue: 0.80),
                                Color(red: 0.08, green: 0.54, blue: 0.98)
                            ]),
                            startPoint: CGPoint(x: r, y: waterY),
                            endPoint: CGPoint(x: r, y: size.height)
                        )
                    )
                }
                .frame(width: 58, height: 58)
                .overlay(
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.8), MiniGameKind.spaceTarget50MB.tintColor],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 2.2
                        )
                )

                Text("\(Int((fillRatio * 100).rounded()))%")
                    .font(.caption.monospacedDigit().weight(.black))
                    .foregroundColor(.white)
                    .shadow(color: .black.opacity(0.5), radius: 2)
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(fillRatio >= 1.0 ? "🎉 能量舱满载达成！" : "聚变空间能量舱")
                        .font(.subheadline.weight(.black))
                        .foregroundColor(fillRatio >= 1.0 ? PPTheme.keepGreen : PPTheme.textPrimary)

                    Spacer()

                    if fillRatio >= 1.0 {
                        Button("冲击翻倍目标") {
                            onUpgradeTier()
                        }
                        .font(.caption2.weight(.heavy))
                        .foregroundColor(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(PPTheme.keepGreen, in: Capsule())
                    }
                }

                Text("已吸收 \(ByteFormatterUtil.format(bytes: collectedBytes)) / 目标 \(ByteFormatterUtil.format(bytes: targetBytes))")
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundColor(PPTheme.textSecondary)
                    .numericRollTransition()

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.primary.opacity(0.08))
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [MiniGameKind.spaceTarget50MB.tintColor, MiniGameKind.spaceTarget50MB.secondaryTintColor],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(8, geo.size.width * CGFloat(fillRatio)))
                    }
                }
                .frame(height: 8)
            }
        }
        .padding(14)
        .frostedGlassCard(cornerRadius: 22)
    }
}

struct ArcadeEmptyPoolNotice: View {
    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "sparkles")
                .font(.largeTitle)
                .foregroundColor(PPTheme.keepGreen)
            Text("当前所有照片已通关完毕！")
                .font(.title3.weight(.bold))
                .foregroundColor(PPTheme.textPrimary)
            Spacer()
        }
    }
}
