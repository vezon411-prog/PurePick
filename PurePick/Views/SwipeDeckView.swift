import SwiftUI
import Photos
import UIKit

/// 包装容器：负责持有 DeckSessionViewModel 生命周期
struct SwipeDeckContainerView: View {
    let scope: SessionScope
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var ledger: DecisionLedgerStore
    @ObservedObject var permissions: DevicePermissionManager
    let isEmbeddedInTab: Bool
    let onJumpToTrash: () -> Void

    @StateObject private var session: DeckSessionViewModel

    init(
        scope: SessionScope,
        library: PhotoLibraryService,
        ledger: DecisionLedgerStore,
        permissions: DevicePermissionManager,
        isEmbeddedInTab: Bool,
        onJumpToTrash: @escaping () -> Void
    ) {
        self.scope = scope
        self.library = library
        self.ledger = ledger
        self.permissions = permissions
        self.isEmbeddedInTab = isEmbeddedInTab
        self.onJumpToTrash = onJumpToTrash
        _session = StateObject(
            wrappedValue: DeckSessionViewModel(
                scope: scope,
                library: library,
                ledger: ledger,
                permissions: permissions
            )
        )
    }

    var body: some View {
        SwipeDeckView(
            session: session,
            library: library,
            ledger: ledger,
            permissions: permissions,
            isEmbeddedInTab: isEmbeddedInTab,
            onJumpToTrash: onJumpToTrash
        )
    }
}

// MARK: - Tinder 标志性高饱和霓虹配色常量

private enum TinderPalette {
    static let nopeCoral = Color(red: 1.00, green: 0.27, blue: 0.35)     // #FF4559 经典左滑珊瑚红
    static let likeEmerald = Color(red: 0.11, green: 0.84, blue: 0.52)   // #1CD785 经典右滑薄荷绿
    static let superSky = Color(red: 0.10, green: 0.66, blue: 1.00)      // #19A8FF 经典上滑星耀蓝
    static let rewindGold = Color(red: 0.96, green: 0.70, blue: 0.05)    // #F5B30D 经典撤回琥珀金
    static let laterViolet = Color(red: 0.62, green: 0.33, blue: 0.94)   // #9E54F0 待定星云紫

    static let brandGradient = LinearGradient(
        colors: [
            Color(red: 0.99, green: 0.16, blue: 0.48),
            Color(red: 1.00, green: 0.38, blue: 0.26)
        ],
        startPoint: .leading,
        endPoint: .trailing
    )
}

private enum TinderThrowDirection {
    case keepRight
    case nopeLeft
    case laterDown
}

/// 离场飞出卡片快照（脱离主叠卡队列独立滑出屏幕，实现 0ms 零锁定连滑！）
private struct DepartingCardItem: Identifiable {
    let id = UUID()
    let stub: AssetStub
    let cachedImage: UIImage?
    let cachedBackdrop: UIImage?
    let direction: TinderThrowDirection
    let startOffset: CGSize
    let startRotation: Double
    let targetOffset: CGSize
    let targetRotation: Double
}

/// Tinder 风格极速挑照片舞台（三层实体叠卡 + 触点枢轴旋转 + 斜角霓虹印章 + 五圆钮实时联动操作坞）
struct SwipeDeckView: View {
    @ObservedObject var session: DeckSessionViewModel
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var ledger: DecisionLedgerStore
    @ObservedObject var permissions: DevicePermissionManager
    let isEmbeddedInTab: Bool
    let onJumpToTrash: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            NordicCanvasBackground()

            VStack(spacing: 0) {
                tinderMinimalHeader
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 8)

                if !session.visibleStackStubs.isEmpty {
                    TinderInteractiveDeckStage(
                        session: session,
                        library: library,
                        canUndo: !ledger.undoStack.isEmpty
                    )
                    .padding(.bottom, isEmbeddedInTab ? 10 : 8)
                } else {
                    emptyOrCompletedStateView
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            session.reconcileQueueWithLedger()
        }
        .onChange(of: library.allStubs.count) { _ in
            session.reconcileQueueWithLedger()
        }
        .onChange(of: permissions.defaultShowXRay) { newDefault in
            session.syncDefaultXRayPreference(newDefault)
        }
        .onChange(of: ledger.keptIDs.count) { _ in
            if session.currentStub == nil {
                session.reconcileQueueWithLedger()
            }
        }
        .onChange(of: ledger.stagedTrash.count) { _ in
            if session.currentStub == nil {
                session.reconcileQueueWithLedger()
            }
        }
        .fullScreenCover(item: $session.activeArenaCluster, onDismiss: {
            session.syncQueueAfterArenaDismissed()
        }) { cluster in
            ArenaDuelView(cluster: cluster, library: library, ledger: ledger)
        }
    }

    // MARK: - Tinder 风格极简顶部导航与渐变进度线（不与 120Hz 手势共享状态，拖拽期间零重绘！）

    private var tinderMinimalHeader: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                if !isEmbeddedInTab {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.body.weight(.bold))
                            .foregroundColor(PPTheme.textPrimary)
                            .frame(width: 36, height: 36)
                            .background(Color.primary.opacity(0.07), in: Circle())
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 18))
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityLabel("返回上一页")
                }

                // Tinder 火焰流光标识 + 标题与计数器
                HStack(spacing: 7) {
                    Image(systemName: "flame.fill")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(TinderPalette.brandGradient)

                    Text(session.scope.navigationTitle)
                        .font(.headline.weight(.black))
                        .foregroundColor(PPTheme.textPrimary)
                        .lineLimit(1)

                    Text(session.progressText)
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundColor(PPTheme.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                        .numericRollTransition()
                }

                Spacer(minLength: 4)

                if session.isScreenshotScope {
                    ScreenshotQuickCleanPillButton(
                        library: library,
                        ledger: ledger,
                        onJumpToTrash: onJumpToTrash
                    )
                } else if ledger.stagedTrash.count > 0 {
                    Button {
                        HapticEngine.shared.thresholdTick()
                        onJumpToTrash()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "trash.fill")
                                .font(.caption2.weight(.bold))
                            Text("待删 \(ledger.stagedTrash.count)")
                                .font(.caption.monospacedDigit().weight(.heavy))
                                .numericRollTransition()
                        }
                        .foregroundColor(TinderPalette.nopeCoral)
                        .padding(.horizontal, 11)
                        .frame(minHeight: 34)
                        .background(TinderPalette.nopeCoral.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 17))
                    .frame(minHeight: 44)
                    .accessibilityLabel("查看待删清单，当前共 \(ledger.stagedTrash.count) 张")
                }

                Button {
                    withAnimation(PPTheme.springSnappy) {
                        session.isXRayEnabled.toggle()
                    }
                    HapticEngine.shared.thresholdTick()
                } label: {
                    Image(systemName: session.isXRayEnabled ? "info.circle.fill" : "info.circle")
                        .font(.body.weight(.semibold))
                        .foregroundColor(session.isXRayEnabled ? .white : PPTheme.textSecondary)
                        .frame(width: 34, height: 34)
                        .background(
                            session.isXRayEnabled
                                ? AnyShapeStyle(TinderPalette.brandGradient)
                                : AnyShapeStyle(Color.primary.opacity(0.07)),
                            in: Circle()
                        )
                }
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 17))
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityIdentifier("deck_xray_btn")
                .accessibilityLabel(session.isXRayEnabled ? "隐藏文件参数" : "显示文件参数")
            }

            // Tinder 标志性极细顶栏进度条
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.08))
                    Capsule()
                        .fill(TinderPalette.brandGradient)
                        .frame(width: max(6, geo.size.width * CGFloat(session.progressRatio)))
                }
            }
            .frame(height: 3)
        }
    }

    // MARK: - 挑选完成页

    private var emptyOrCompletedStateView: some View {
        VStack(spacing: 18) {
            Spacer()
            ZStack {
                Circle()
                    .fill(TinderPalette.likeEmerald.opacity(0.14))
                    .frame(width: 82, height: 82)
                Image(systemName: "checkmark.seal.fill")
                    .font(.largeTitle)
                    .foregroundColor(TinderPalette.likeEmerald)
            }
            .accessibilityHidden(true)

            Text("这一组照片已全部挑完")
                .font(.title3.weight(.black))
                .foregroundColor(PPTheme.textPrimary)

            Text("淘汰的照片都在“待删清单”里安全存放，确认无误后再统一清理腾出空间。")
                .font(.subheadline)
                .foregroundColor(PPTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)

            HStack(spacing: 12) {
                if ledger.stagedTrash.count > 0 {
                    Button {
                        onJumpToTrash()
                    } label: {
                        Text("去待删清单确认 (\(ledger.stagedTrash.count))")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 22)
                            .frame(minHeight: 48)
                            .background(TinderPalette.brandGradient, in: Capsule())
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 24))
                }

                if !isEmbeddedInTab {
                    Button {
                        dismiss()
                    } label: {
                        Text("返回首页")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(PPTheme.accentBlue)
                            .padding(.horizontal, 20)
                            .frame(minHeight: 48)
                            .background(PPTheme.accentBlue.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 24))
                } else {
                    Button {
                        withAnimation(PPTheme.springSmooth) {
                            session.rebuildQueue()
                        }
                    } label: {
                        Text("刷新相册")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(PPTheme.accentBlue)
                            .padding(.horizontal, 20)
                            .frame(minHeight: 48)
                            .background(PPTheme.accentBlue.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 24))
                }
            }
            Spacer()
        }
    }
}

// MARK: - 独立 120Hz 手势隔离叠卡舞台（拖拽状态 100% 局部化，零父级视图失效、零锁定极速连滑）

private struct TinderInteractiveDeckStage: View {
    @ObservedObject var session: DeckSessionViewModel
    @ObservedObject var library: PhotoLibraryService
    let canUndo: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    @State private var dragOffset: CGSize = .zero
    @State private var pivotSign: Double = 1.0
    @State private var didLockDragPivot: Bool = false
    @State private var cardZoomScale: CGFloat = 1.0
    @State private var hasTriggeredThresholdTick: Bool = false
    @State private var departingCards: [DepartingCardItem] = []

    private let horizontalThreshold: CGFloat = 80
    private let verticalThreshold: CGFloat = 95

    /// 0 -> 1 归一化拖拽进度，实时驱动底层第 2、3 张实体卡平滑上浮放大
    private var dragLiftProgress: CGFloat {
        min(1.0, hypot(dragOffset.width, dragOffset.height) / 110.0)
    }

    /// -1 (满左滑 NOPE) ... 0 ... +1 (满右滑 KEEP)，实时驱动底部 Tinder 圆形按钮膨胀变色
    private var horizontalBias: CGFloat {
        max(-1.0, min(1.0, dragOffset.width / horizontalThreshold))
    }

    /// -1 (满上滑 SUPER) ... 0 ... +1 (满下滑 LATER)
    private var verticalBias: CGFloat {
        guard abs(dragOffset.width) < horizontalThreshold * 0.85 else { return 0 }
        return max(-1.0, min(1.0, dragOffset.height / verticalThreshold))
    }

    private var currentRotationDegrees: Double {
        guard !reduceMotion else { return 0 }
        return Double(dragOffset.width / 20.0) * pivotSign
    }

    var body: some View {
        let visibleCards = session.visibleStackStubs

        VStack(spacing: 14) {
            GeometryReader { geo in
                ZStack {
                    // 1. 三层稳定 ID 实体卡片栈（倒序排列使 index 0 在最顶层；切卡时 index 1 原地零销毁晋升为 index 0！）
                    ForEach(Array(visibleCards.enumerated().reversed()), id: \.element.id) { index, stub in
                        let isTop = (index == 0)

                        SingleAssetStageCard(
                            stub: stub,
                            xray: isTop ? session.currentXRay : nil,
                            showXRay: isTop ? session.isXRayEnabled : false,
                            momentCluster: isTop ? session.currentMomentCluster : nil,
                            library: library,
                            isForegroundCard: isTop,
                            onOpenMomentArena: isTop ? { session.openMomentArena() } : nil
                        )
                        .overlay {
                            if isTop {
                                tinderCornerStampOverlay
                            }
                        }
                        .scaleEffect(isTop ? cardZoomScale : backgroundCardScale(for: index))
                        .offset(
                            x: isTop ? dragOffset.width : 0,
                            y: isTop ? dragOffset.height : backgroundCardYOffset(for: index)
                        )
                        .rotationEffect(.degrees(isTop ? currentRotationDegrees : 0))
                        .zIndex(Double(10 - index))
                        .allowsHitTesting(isTop)
                        .accessibilityHidden(!isTop)
                        .gesture(isTop ? tinderDragGesture(cardHeight: geo.size.height) : nil)
                        .simultaneousGesture(isTop ? pinchZoomGesture : nil)
                    }

                    // 2. 独立飞出动画层（手指松开瞬间接管旧卡飞出屏幕，底层新卡 0ms 立即响应下一次滑动！）
                    ForEach(departingCards) { item in
                        DepartingCardFlyoutView(item: item)
                            .zIndex(30)
                            .allowsHitTesting(false)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, 12)
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.12),
                radius: 14,
                y: 6
            )

            // 3. Tinder 经典五圆球响应式悬浮操作坞（小 - 大 - 中 - 大 - 小）
            tinderFiveOrbActionDock
                .padding(.horizontal, 18)
        }
    }

    private func backgroundCardScale(for depth: Int) -> CGFloat {
        if reduceMotion { return 1.0 }
        if depth == 1 {
            return 0.952 + 0.048 * dragLiftProgress
        }
        return 0.906 + 0.046 * dragLiftProgress
    }

    private func backgroundCardYOffset(for depth: Int) -> CGFloat {
        if reduceMotion { return 0 }
        if depth == 1 {
            return 9.0 * (1.0 - dragLiftProgress)
        }
        return 18.0 - 9.0 * dragLiftProgress
    }

    // MARK: - Tinder 触点感知枢轴滑卡手势（按住上半部与下半部产生真实物理扑克牌反向旋转力矩）

    private func tinderDragGesture(cardHeight: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 5)
            .onChanged { value in
                guard cardZoomScale <= 1.04 else { return }
                if !didLockDragPivot {
                    didLockDragPivot = true
                    pivotSign = (value.startLocation.y < cardHeight * 0.58) ? 1.0 : -0.65
                }
                dragOffset = value.translation

                let crossed = abs(dragOffset.width) > horizontalThreshold
                    || abs(dragOffset.height) > verticalThreshold
                if crossed && !hasTriggeredThresholdTick {
                    hasTriggeredThresholdTick = true
                    HapticEngine.shared.thresholdTick()
                } else if !crossed {
                    hasTriggeredThresholdTick = false
                }
            }
            .onEnded { value in
                didLockDragPivot = false
                hasTriggeredThresholdTick = false
                guard session.currentStub != nil else {
                    dragOffset = .zero
                    return
                }

                let dx = value.translation.width
                let dy = value.translation.height
                let predX = value.predictedEndTranslation.width
                let predY = value.predictedEndTranslation.height

                let isRight = dx > horizontalThreshold || (dx > 34 && predX > 140)
                let isLeft = dx < -horizontalThreshold || (dx < -34 && predX < -140)
                let isDown = (dy > verticalThreshold || (dy > 42 && predY > 165)) && abs(dx) < horizontalThreshold
                let isUp = (dy < -verticalThreshold || (dy < -42 && predY < -165)) && abs(dx) < horizontalThreshold

                if isRight {
                    commitInstantThrow(.keepRight, velocityY: predY - dy)
                } else if isLeft {
                    commitInstantThrow(.nopeLeft, velocityY: predY - dy)
                } else if isDown {
                    commitInstantThrow(.laterDown, velocityY: 0)
                } else if isUp {
                    withAnimation(.interpolatingSpring(stiffness: 340, damping: 24)) {
                        dragOffset = .zero
                    }
                    Task {
                        await session.toggleFavoriteOnCurrent()
                    }
                } else {
                    // 未过阈值：Tinder 标志性高刚度微弹回正
                    withAnimation(.interpolatingSpring(stiffness: 360, damping: 25)) {
                        dragOffset = .zero
                    }
                }
            }
    }

    private var pinchZoomGesture: some Gesture {
        MagnificationGesture()
            .onChanged { val in
                cardZoomScale = min(max(1.0, val), 3.2)
            }
            .onEnded { _ in
                withAnimation(.interpolatingSpring(stiffness: 340, damping: 26)) {
                    cardZoomScale = 1.0
                }
            }
    }

    /// 零等待瞬时飞牌提交：旧卡进入独立飞出层，新卡在 0ms 内原地接管手势
    private func commitInstantThrow(_ direction: TinderThrowDirection, velocityY: CGFloat = 0) {
        guard let activeStub = session.currentStub else { return }

        if !reduceMotion {
            let cachedHit = library.cachedDecodedImage(for: activeStub.id)
            let targetOffset: CGSize
            let targetRot: Double

            switch direction {
            case .keepRight:
                targetOffset = CGSize(width: 540, height: dragOffset.height + velocityY * 0.25)
                targetRot = currentRotationDegrees + 18.0 * pivotSign
            case .nopeLeft:
                targetOffset = CGSize(width: -540, height: dragOffset.height + velocityY * 0.25)
                targetRot = currentRotationDegrees - 18.0 * pivotSign
            case .laterDown:
                targetOffset = CGSize(width: dragOffset.width * 0.35, height: 680)
                targetRot = currentRotationDegrees * 0.5
            }

            let snapshot = DepartingCardItem(
                stub: activeStub,
                cachedImage: cachedHit?.image,
                cachedBackdrop: cachedHit?.backdrop,
                direction: direction,
                startOffset: dragOffset,
                startRotation: currentRotationDegrees,
                targetOffset: targetOffset,
                targetRotation: targetRot
            )
            departingCards.append(snapshot)
            let snapID = snapshot.id
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 250_000_000)
                departingCards.removeAll { $0.id == snapID }
            }
        }

        // 无动画瞬时归零顶卡偏移并推进队列，底层已放大至 ~1.0 的下一张卡零跳变无缝接管！
        var resetTx = Transaction()
        resetTx.disablesAnimations = true
        withTransaction(resetTx) {
            dragOffset = .zero
            pivotSign = 1.0
        }

        withAnimation(.interpolatingSpring(stiffness: 320, damping: 28)) {
            switch direction {
            case .keepRight:
                session.decideKeepCurrent()
            case .nopeLeft:
                session.decideStageTrashCurrent()
            case .laterDown:
                session.decideFreezeIceboxCurrent()
            }
        }
    }

    // MARK: - Tinder 经典双线霓虹斜角印章（置于卡片左上/右上角，绝不遮挡画面中心主体！）

    @ViewBuilder
    private var tinderCornerStampOverlay: some View {
        let dx = dragOffset.width
        let dy = dragOffset.height

        ZStack {
            if dx > 22 {
                let progress = min(1.0, Double((dx - 18) / 68.0))
                TinderNeonOutlineStamp(
                    primaryText: "保留",
                    subText: "KEEP",
                    color: TinderPalette.likeEmerald,
                    tiltDegrees: -15
                )
                .opacity(progress)
                .scaleEffect(0.86 + 0.14 * progress)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.top, 52)
                .padding(.leading, 22)
            } else if dx < -22 {
                let progress = min(1.0, Double((-dx - 18) / 68.0))
                TinderNeonOutlineStamp(
                    primaryText: "删除",
                    subText: "NOPE",
                    color: TinderPalette.nopeCoral,
                    tiltDegrees: 15
                )
                .opacity(progress)
                .scaleEffect(0.86 + 0.14 * progress)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(.top, 52)
                .padding(.trailing, 22)
            } else if dy > 28 {
                let progress = min(1.0, Double((dy - 22) / 72.0))
                TinderNeonOutlineStamp(
                    primaryText: "待定",
                    subText: "LATER",
                    color: TinderPalette.laterViolet,
                    tiltDegrees: 0
                )
                .opacity(progress)
                .scaleEffect(0.88 + 0.12 * progress)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, 56)
            } else if dy < -28 {
                let progress = min(1.0, Double((-dy - 22) / 72.0))
                TinderNeonOutlineStamp(
                    primaryText: "收藏",
                    subText: "SUPER",
                    color: TinderPalette.superSky,
                    tiltDegrees: 0
                )
                .opacity(progress)
                .scaleEffect(0.88 + 0.12 * progress)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 86)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: - Tinder 经典五圆钮悬浮操作栏（手指拖拽卡片时对应圆钮实时膨胀点亮！）

    private var tinderFiveOrbActionDock: some View {
        let nopeHighlight = max(0, -horizontalBias)
        let keepHighlight = max(0, horizontalBias)
        let favHighlight = max(0, -verticalBias)
        let laterHighlight = max(0, verticalBias)
        let isFav = (session.currentStub?.isFavorite == true)

        return HStack(spacing: 14) {
            // 1. 小圆钮：撤回 Rewind (46pt 琥珀金)
            TinderOrbActionButton(
                diameter: 46,
                icon: "arrow.uturn.backward",
                iconFont: .body.weight(.heavy),
                tint: TinderPalette.rewindGold,
                activeFillProgress: 0,
                isDisabled: !canUndo,
                identifier: "deck_undo_btn",
                accessibilityTitle: "撤回上一张"
            ) {
                withAnimation(.interpolatingSpring(stiffness: 320, damping: 26)) {
                    dragOffset = .zero
                    session.undoLastStep()
                }
            }

            // 2. 主大圆钮：删除 Nope (62pt 珊瑚红)
            TinderOrbActionButton(
                diameter: 62,
                icon: "xmark",
                iconFont: .title2.weight(.black),
                tint: TinderPalette.nopeCoral,
                activeFillProgress: nopeHighlight,
                identifier: "dock_trash_btn",
                accessibilityTitle: "放入待删清单（左滑）"
            ) {
                commitInstantThrow(.nopeLeft)
            }

            // 3. 中圆钮：收藏 Super Star (48pt 星耀蓝)
            TinderOrbActionButton(
                diameter: 48,
                icon: isFav ? "star.fill" : "star.fill",
                iconFont: .headline.weight(.black),
                tint: TinderPalette.superSky,
                activeFillProgress: isFav ? 1.0 : favHighlight,
                identifier: "dock_fav_btn",
                accessibilityTitle: isFav ? "取消系统收藏（上滑）" : "加入系统收藏（上滑）"
            ) {
                Task { await session.toggleFavoriteOnCurrent() }
            }

            // 4. 主大圆钮：保留 Like (62pt 薄荷翠绿)
            TinderOrbActionButton(
                diameter: 62,
                icon: "heart.fill",
                iconFont: .title2.weight(.black),
                tint: TinderPalette.likeEmerald,
                activeFillProgress: keepHighlight,
                identifier: "dock_keep_btn",
                accessibilityTitle: "保留这张照片（右滑）"
            ) {
                commitInstantThrow(.keepRight)
            }

            // 5. 小圆钮：待定 Later (46pt 星云紫)
            TinderOrbActionButton(
                diameter: 46,
                icon: "clock.fill",
                iconFont: .body.weight(.heavy),
                tint: TinderPalette.laterViolet,
                activeFillProgress: laterHighlight,
                identifier: "dock_icebox_btn",
                accessibilityTitle: "先放待定区（下滑）"
            ) {
                commitInstantThrow(.laterDown)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 独立离场飞出卡片渲染视图（纯 GPU 位图平移旋转，0 开销）

private struct DepartingCardFlyoutView: View {
    let item: DepartingCardItem
    @State private var flyOut: Bool = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color(red: 0.10, green: 0.10, blue: 0.12))

                if let backdrop = item.cachedBackdrop {
                    Image(uiImage: backdrop)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                }

                if let img = item.cachedImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFit()
                        .frame(width: geo.size.width, height: geo.size.height)
                }

                // 飞出瞬间保留对应印章高光反馈
                switch item.direction {
                case .keepRight:
                    TinderNeonOutlineStamp(primaryText: "保留", subText: "KEEP", color: TinderPalette.likeEmerald, tiltDegrees: -15)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(.top, 52)
                        .padding(.leading, 22)
                case .nopeLeft:
                    TinderNeonOutlineStamp(primaryText: "删除", subText: "NOPE", color: TinderPalette.nopeCoral, tiltDegrees: 15)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(.top, 52)
                        .padding(.trailing, 22)
                case .laterDown:
                    TinderNeonOutlineStamp(primaryText: "待定", subText: "LATER", color: TinderPalette.laterViolet, tiltDegrees: 0)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .padding(.top, 56)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .offset(flyOut ? item.targetOffset : item.startOffset)
            .rotationEffect(.degrees(flyOut ? item.targetRotation : item.startRotation))
            .opacity(flyOut ? 0.0 : 1.0)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.22)) {
                flyOut = true
            }
        }
    }
}

// MARK: - Tinder 经典粗边框霓虹斜印章

private struct TinderNeonOutlineStamp: View {
    let primaryText: String
    let subText: String
    let color: Color
    let tiltDegrees: Double

    var body: some View {
        HStack(spacing: 6) {
            Text(primaryText)
                .font(.title2.weight(.black))
            Text(subText)
                .font(.headline.weight(.black))
        }
        .foregroundColor(color)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Color.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(color, lineWidth: 3.8)
        )
        .shadow(color: color.opacity(0.45), radius: 8, y: 2)
        .rotationEffect(.degrees(tiltDegrees))
    }
}

// MARK: - Tinder 悬浮圆形高弹物理按钮（支持手指拖卡时联动膨胀与实心填充变色）

private struct TinderOrbActionButton: View {
    @Environment(\.colorScheme) private var colorScheme
    let diameter: CGFloat
    let icon: String
    let iconFont: Font
    let tint: Color
    let activeFillProgress: CGFloat
    var isDisabled: Bool = false
    let identifier: String
    let accessibilityTitle: String
    let action: () -> Void

    var body: some View {
        let clampedFill = max(0.0, min(1.0, activeFillProgress))
        let isFilled = clampedFill > 0.18

        Button(action: action) {
            ZStack {
                // 基础纯白（浅色模式）/ 深曜石（深色模式）高质感悬浮圆盘
                Circle()
                    .fill(
                        colorScheme == .dark
                            ? Color(red: 0.14, green: 0.15, blue: 0.18)
                            : Color.white
                    )

                // 手指拖拽倾向联动实心霓虹填充层
                Circle()
                    .fill(tint)
                    .opacity(Double(clampedFill))

                Circle()
                    .strokeBorder(
                        isDisabled
                            ? Color.primary.opacity(0.06)
                            : tint.opacity(colorScheme == .dark ? 0.35 : 0.20),
                        lineWidth: 1.2
                    )

                Image(systemName: icon)
                    .font(iconFont)
                    .foregroundColor(
                        isDisabled
                            ? PPTheme.textMuted.opacity(0.45)
                            : (isFilled ? .white : tint)
                    )
            }
            .frame(width: diameter, height: diameter)
            .scaleEffect(1.0 + 0.18 * clampedFill)
            .shadow(
                color: isDisabled
                    ? .clear
                    : (isFilled
                        ? tint.opacity(0.42)
                        : Color.black.opacity(colorScheme == .dark ? 0.38 : 0.10)),
                radius: isFilled ? 12 : 8,
                y: 4
            )
        }
        .buttonStyle(TinderOrbPressStyle())
        .disabled(isDisabled)
        .accessibilityIdentifier(identifier)
        .accessibilityLabel(accessibilityTitle)
    }
}

private struct TinderOrbPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1.0)
            .animation(.spring(response: 0.20, dampingFraction: 0.62), value: configuration.isPressed)
    }
}
