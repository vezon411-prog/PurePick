import SwiftUI
import Photos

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

private enum CardThrowDirection {
    case keepRight
    case trashLeft
    case pendingDown
}

/// 挑照片主界面（App Store 通透配色 + 沉浸式液态玻璃状态栏 + 120Hz 速度感知弹簧滑卡与后卡联动抬升）
struct SwipeDeckView: View {
    @ObservedObject var session: DeckSessionViewModel
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var ledger: DecisionLedgerStore
    @ObservedObject var permissions: DevicePermissionManager
    let isEmbeddedInTab: Bool
    let onJumpToTrash: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var dragOffset: CGSize = .zero
    @State private var cardZoomScale: CGFloat = 1.0
    @State private var hasTriggeredThresholdTick: Bool = false
    @State private var transitioningAssetID: String? = nil

    private let horizontalSwipeThreshold: CGFloat = 90
    private let verticalSwipeThreshold: CGFloat = 100

    /// 后置下一张卡片随手指拖拽距离丝滑放大与提亮（0 -> 1）
    private var interactiveDragProgress: CGFloat {
        let distance = hypot(dragOffset.width, dragOffset.height)
        return min(1.0, distance / 115.0)
    }

    var body: some View {
        ZStack {
            NordicCanvasBackground()

            VStack(spacing: 12) {
                if let current = session.currentStub {
                    ZStack {
                        if let next = session.nextStub {
                            SingleAssetStageCard(
                                stub: next,
                                xray: nil,
                                showXRay: false,
                                library: library,
                                isForegroundCard: false
                            )
                            .scaleEffect(reduceMotion ? 1.0 : (0.94 + 0.06 * interactiveDragProgress))
                            .opacity(0.55 + 0.45 * Double(interactiveDragProgress))
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                        }

                        SingleAssetStageCard(
                            stub: current,
                            xray: session.currentXRay,
                            showXRay: session.isXRayEnabled,
                            library: library,
                            isForegroundCard: true
                        )
                        .id(current.id)
                        .scaleEffect(cardZoomScale)
                        .offset(dragOffset)
                        .rotationEffect(.degrees(reduceMotion ? 0 : Double(dragOffset.width / 22.0)))
                        .overlay(alignment: .center) {
                            gestureIntentStamp
                        }
                        .gesture(cardDragGesture)
                        .simultaneousGesture(
                            MagnificationGesture()
                                .onChanged { val in
                                    cardZoomScale = min(max(1.0, val), 3.5)
                                }
                                .onEnded { _ in
                                    withAnimation(PPTheme.springSnappy) {
                                        cardZoomScale = 1.0
                                    }
                                }
                        )
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 14)
                    .padding(.top, 6)

                    if let cluster = session.availableMomentCluster {
                        momentArenaPromptPill(cluster: cluster)
                            .transition(.scale(scale: 0.94).combined(with: .opacity))
                    }

                    bottomFloatingGlassDock
                } else {
                    emptyOrCompletedStateView
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                }
            }
            .padding(.bottom, isEmbeddedInTab ? 12 : 10)
            .animation(PPTheme.springSmooth, value: session.currentStub?.id)
        }
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            GlassStatusHeaderBar {
                topStatusHeaderContent
            }
        }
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
        .sheet(isPresented: $session.showSprintMilestone) {
            sprintMilestoneSheet
                .presentationDetents([.medium])
        }
    }

    // MARK: - 沉浸式毛玻璃状态栏顶栏（带原生半透明模糊与极细底部分割线）

    private var topStatusHeaderContent: some View {
        HStack(spacing: 10) {
            if !isEmbeddedInTab {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.body.weight(.semibold))
                        .foregroundColor(PPTheme.accentBlue)
                        .frame(width: 40, height: 40)
                        .background(PPTheme.accentBlue.opacity(0.10), in: Circle())
                }
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 20))
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityLabel("返回上一页")
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(session.scope.navigationTitle)
                    .font(.headline.weight(.bold))
                    .foregroundColor(PPTheme.textPrimary)
                HStack(spacing: 6) {
                    Text(session.progressText)
                        .font(.caption.monospacedDigit().weight(.medium))
                        .foregroundColor(PPTheme.textSecondary)
                        .numericRollTransition()
                    Text("· 本轮 \(session.sprintStepCount % session.sprintGoal)/\(session.sprintGoal)")
                        .font(.caption.monospacedDigit().weight(.medium))
                        .foregroundColor(PPTheme.accentBlue)
                        .numericRollTransition()
                }
            }
            .accessibilityElement(children: .combine)

            Spacer()

            Button {
                withAnimation(PPTheme.springSnappy) {
                    session.isXRayEnabled.toggle()
                }
                HapticEngine.shared.thresholdTick()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: session.isXRayEnabled ? "info.circle.fill" : "info.circle")
                        .font(.caption.weight(.semibold))
                        .symbolReplaceTransition()
                    Text("详情")
                        .font(.caption.weight(.semibold))
                }
                .foregroundColor(session.isXRayEnabled ? .white : PPTheme.accentBlue)
                .padding(.horizontal, 12)
                .frame(minHeight: 34)
                .background(
                    session.isXRayEnabled ? PPTheme.accentBlue : PPTheme.accentBlue.opacity(0.12),
                    in: Capsule()
                )
            }
            .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 17))
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityIdentifier("deck_xray_btn")
            .accessibilityLabel(session.isXRayEnabled ? "隐藏照片详情" : "显示照片详情")

            Button {
                guard transitioningAssetID == nil else { return }
                withAnimation(PPTheme.springSmooth) {
                    dragOffset = .zero
                    session.undoLastStep()
                }
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor((ledger.undoStack.isEmpty || transitioningAssetID != nil) ? PPTheme.textMuted : PPTheme.accentBlue)
                    .frame(width: 38, height: 38)
                    .background(Color.primary.opacity(0.06), in: Circle())
            }
            .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 19))
            .frame(minWidth: 44, minHeight: 44)
            .disabled(ledger.undoStack.isEmpty || transitioningAssetID != nil)
            .accessibilityIdentifier("deck_undo_btn")
            .accessibilityLabel("撤回上一步")
        }
    }

    // MARK: - 120Hz 速度感知弹簧滑卡手势（支持轻快甩动 + 按钮同向飞出）

    private var cardDragGesture: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard transitioningAssetID == nil, cardZoomScale <= 1.05 else { return }
                dragOffset = value.translation
                let crossed = abs(dragOffset.width) > horizontalSwipeThreshold
                    || abs(dragOffset.height) > verticalSwipeThreshold
                if crossed && !hasTriggeredThresholdTick {
                    hasTriggeredThresholdTick = true
                    HapticEngine.shared.thresholdTick()
                } else if !crossed {
                    hasTriggeredThresholdTick = false
                }
            }
            .onEnded { value in
                guard transitioningAssetID == nil, session.currentStub != nil else { return }
                hasTriggeredThresholdTick = false
                let dx = value.translation.width
                let dy = value.translation.height
                let predX = value.predictedEndTranslation.width
                let predY = value.predictedEndTranslation.height

                let isRightSwipe = dx > horizontalSwipeThreshold || (dx > 45 && predX > 165)
                let isLeftSwipe = dx < -horizontalSwipeThreshold || (dx < -45 && predX < -165)
                let isDownSwipe = (dy > verticalSwipeThreshold || (dy > 50 && predY > 180)) && abs(dx) < horizontalSwipeThreshold
                let isUpSwipe = (dy < -verticalSwipeThreshold || (dy < -50 && predY < -180)) && abs(dx) < horizontalSwipeThreshold

                if isRightSwipe {
                    animateThrowAndCommit(.keepRight, initialY: dy)
                } else if isLeftSwipe {
                    animateThrowAndCommit(.trashLeft, initialY: dy)
                } else if isDownSwipe {
                    animateThrowAndCommit(.pendingDown, initialX: dx)
                } else if isUpSwipe {
                    withAnimation(PPTheme.springSmooth) {
                        dragOffset = .zero
                    }
                    Task {
                        await session.toggleFavoriteOnCurrent()
                    }
                } else {
                    withAnimation(PPTheme.springSmooth) {
                        dragOffset = .zero
                    }
                }
            }
    }

    private func animateThrowAndCommit(_ direction: CardThrowDirection, initialX: CGFloat = 0, initialY: CGFloat = 0) {
        guard transitioningAssetID == nil, let activeID = session.currentStub?.id else { return }
        transitioningAssetID = activeID

        let targetOffset: CGSize
        switch direction {
        case .keepRight:
            targetOffset = CGSize(width: 480, height: initialY * 0.4)
        case .trashLeft:
            targetOffset = CGSize(width: -480, height: initialY * 0.4)
        case .pendingDown:
            targetOffset = CGSize(width: initialX * 0.25, height: 560)
        }

        if reduceMotion {
            commitDirectionAction(direction, expectedAssetID: activeID)
            transitioningAssetID = nil
            return
        }

        withAnimation(PPTheme.cardThrowSpring) {
            dragOffset = targetOffset
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) {
                dragOffset = .zero
            }
            commitDirectionAction(direction, expectedAssetID: activeID)
            transitioningAssetID = nil
        }
    }

    private func commitDirectionAction(_ direction: CardThrowDirection, expectedAssetID: String) {
        guard session.currentStub?.id == expectedAssetID else { return }
        switch direction {
        case .keepRight:
            session.decideKeepCurrent()
        case .trashLeft:
            session.decideStageTrashCurrent()
        case .pendingDown:
            session.decideFreezeIceboxCurrent()
        }
    }

    // MARK: - 手势方向直观印章

    @ViewBuilder
    private var gestureIntentStamp: some View {
        let dx = dragOffset.width
        let dy = dragOffset.height

        if dx > 38 {
            IntentBadgeView(text: "保留", icon: "checkmark.circle.fill", color: PPTheme.keepGreen)
                .opacity(min(1.0, Double((dx - 28) / 70.0)))
                .scaleEffect(0.92 + 0.08 * min(1.0, (dx - 28) / 70.0))
        } else if dx < -38 {
            IntentBadgeView(text: "放入待删", icon: "trash.fill", color: PPTheme.deleteRed)
                .opacity(min(1.0, Double((-dx - 28) / 70.0)))
                .scaleEffect(0.92 + 0.08 * min(1.0, (-dx - 28) / 70.0))
        } else if dy > 42 {
            IntentBadgeView(text: "先放待定", icon: "clock.fill", color: PPTheme.pendingIndigo)
                .opacity(min(1.0, Double((dy - 32) / 75.0)))
                .scaleEffect(0.92 + 0.08 * min(1.0, (dy - 32) / 75.0))
        } else if dy < -42 {
            IntentBadgeView(text: "切换收藏", icon: "heart.fill", color: PPTheme.deleteRed)
                .opacity(min(1.0, Double((-dy - 32) / 75.0)))
                .scaleEffect(0.92 + 0.08 * min(1.0, (-dy - 32) / 75.0))
        }
    }

    // MARK: - 相似连拍对比悬浮胶囊

    private func momentArenaPromptPill(cluster: MomentCluster) -> some View {
        Button {
            session.openMomentArena()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "rectangle.split.1x2.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(PPTheme.accentBlue)
                Text("发现连拍 \(cluster.count) 张 · 点此上下放大对比")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(PPTheme.textPrimary)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .foregroundColor(PPTheme.textSecondary)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 42)
            .floatingLiquidGlass(cornerRadius: 21, interactive: true)
        }
        .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 21))
        .accessibilityIdentifier("deck_arena_pill")
        .accessibilityLabel("发现连拍 \(cluster.count) 张，点击进入上下大图同步对比")
    }

    // MARK: - 底部悬浮液态玻璃操作栏（点击同样享有丝滑飞出动画）

    @ViewBuilder
    private var bottomFloatingGlassDock: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 12.0) {
                dockButtonsRow
            }
            .padding(.horizontal, 16)
        } else {
            dockButtonsRow
                .padding(.horizontal, 16)
        }
    }

    private var dockButtonsRow: some View {
        HStack(spacing: 8) {
            GlassDockButton(
                title: "删除",
                hint: "左滑",
                icon: "trash",
                tint: PPTheme.deleteRed,
                identifier: "dock_trash_btn",
                accessibilityTitle: "放入待删清单"
            ) {
                animateThrowAndCommit(.trashLeft)
            }

            GlassDockButton(
                title: "待定",
                hint: "下滑",
                icon: "clock",
                tint: PPTheme.pendingIndigo,
                identifier: "dock_icebox_btn",
                accessibilityTitle: "先放进待定区稍后再看"
            ) {
                animateThrowAndCommit(.pendingDown)
            }

            GlassDockButton(
                title: session.currentStub?.isFavorite == true ? "已收藏" : "收藏",
                hint: "上滑",
                icon: session.currentStub?.isFavorite == true ? "heart.fill" : "heart",
                tint: session.currentStub?.isFavorite == true ? PPTheme.deleteRed : PPTheme.textSecondary,
                identifier: "dock_fav_btn",
                accessibilityTitle: session.currentStub?.isFavorite == true ? "取消相册收藏" : "加入相册收藏"
            ) {
                guard transitioningAssetID == nil else { return }
                Task { await session.toggleFavoriteOnCurrent() }
            }

            GlassDockButton(
                title: "保留",
                hint: "右滑",
                icon: "checkmark",
                tint: PPTheme.accentBlue,
                isPrimary: true,
                identifier: "dock_keep_btn",
                accessibilityTitle: "保留这张照片"
            ) {
                animateThrowAndCommit(.keepRight)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .floatingLiquidGlass(cornerRadius: 26)
    }

    // MARK: - 挑选完成页

    private var emptyOrCompletedStateView: some View {
        VStack(spacing: 18) {
            Spacer()
            ZStack {
                Circle()
                    .fill(PPTheme.keepGreen.opacity(0.14))
                    .frame(width: 78, height: 78)
                Image(systemName: "checkmark.circle.fill")
                    .font(.largeTitle)
                    .foregroundColor(PPTheme.keepGreen)
            }
            .accessibilityHidden(true)

            Text("这一组照片已全部挑完")
                .font(.title3.weight(.bold))
                .foregroundColor(PPTheme.textPrimary)

            Text("挑出来不要的照片都在“待删”清单里，确认无误后再统一删除腾出空间。")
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
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 20)
                            .frame(minHeight: 46)
                            .background(PPTheme.accentBlue, in: Capsule())
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 23))
                }

                if !isEmbeddedInTab {
                    Button {
                        dismiss()
                    } label: {
                        Text("返回首页")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(PPTheme.accentBlue)
                            .padding(.horizontal, 20)
                            .frame(minHeight: 46)
                            .background(PPTheme.accentBlue.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 23))
                } else {
                    Button {
                        withAnimation(PPTheme.springSmooth) {
                            session.rebuildQueue()
                        }
                    } label: {
                        Text("刷新照片")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(PPTheme.accentBlue)
                            .padding(.horizontal, 20)
                            .frame(minHeight: 46)
                            .background(PPTheme.accentBlue.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 23))
                }
            }
            Spacer()
        }
    }

    // MARK: - 满 30 张阶段小结弹窗

    private var sprintMilestoneSheet: some View {
        ZStack {
            NordicCanvasBackground()

            VStack(spacing: 20) {
                ZStack {
                    Circle()
                        .fill(PPTheme.accentBlue.opacity(0.12))
                        .frame(width: 72, height: 72)
                    Image(systemName: "sparkles")
                        .font(.title)
                        .foregroundColor(PPTheme.accentBlue)
                }
                .padding(.top, 24)
                .accessibilityHidden(true)

                Text("已挑完一组 30 张照片")
                    .font(.title3.weight(.bold))
                    .foregroundColor(PPTheme.textPrimary)

                Text("本轮累计看了 \(session.sprintStepCount) 张，待删清单里共有 \(ledger.stagedTrash.count) 张照片（预计可腾出 **\(ByteFormatterUtil.format(bytes: ledger.stagedTotalBytes))**）。")
                    .font(.subheadline)
                    .foregroundColor(PPTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 26)

                VStack(spacing: 12) {
                    Button {
                        session.showSprintMilestone = false
                    } label: {
                        Text("继续挑下一组 30 张")
                            .font(.body.weight(.semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(PPTheme.accentBlue, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 16))

                    if ledger.stagedTrash.count > 0 {
                        Button {
                            session.showSprintMilestone = false
                            onJumpToTrash()
                        } label: {
                            Text("先去待删清单清理空间")
                                .font(.body.weight(.semibold))
                                .foregroundColor(PPTheme.accentBlue)
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .background(PPTheme.accentBlue.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 16))
                    }
                }
                .padding(.horizontal, 24)
                Spacer()
            }
        }
    }
}

private struct IntentBadgeView: View {
    let text: String
    let icon: String
    let color: Color

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.body.weight(.bold))
            Text(text)
                .font(.headline.weight(.bold))
        }
        .foregroundColor(.white)
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .background(color.opacity(0.92), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(0.35), lineWidth: 1.0)
        )
        .shadow(color: color.opacity(0.35), radius: 12, y: 5)
        .accessibilityHidden(true)
    }
}

private struct GlassDockButton: View {
    let title: String
    let hint: String
    let icon: String
    let tint: Color
    var isPrimary: Bool = false
    let identifier: String
    let accessibilityTitle: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.body.weight(.semibold))
                    .foregroundColor(isPrimary ? .white : tint)
                    .frame(height: 22)
                    .symbolReplaceTransition()

                Text(title)
                    .font(.caption.weight(.bold))
                    .foregroundColor(isPrimary ? .white : PPTheme.textPrimary)

                Text(hint)
                    .font(.caption2)
                    .foregroundColor(isPrimary ? .white.opacity(0.82) : PPTheme.textSecondary)
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            .padding(.vertical, 4)
            .background {
                if isPrimary {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(tint)
                        .shadow(color: tint.opacity(0.28), radius: 8, y: 3)
                }
            }
        }
        .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 18))
        .accessibilityIdentifier(identifier)
        .accessibilityLabel("\(accessibilityTitle)（也可\(hint)操作）")
    }
}
