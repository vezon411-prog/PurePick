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

/// 四向手势精筛主舞台（清冷雾面玻璃风：画面留白通透，悬浮玻璃控制坞一眼明了）
struct SwipeDeckView: View {
    @ObservedObject var session: DeckSessionViewModel
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var ledger: DecisionLedgerStore
    @ObservedObject var permissions: DevicePermissionManager
    let isEmbeddedInTab: Bool
    let onJumpToTrash: () -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var dragOffset: CGSize = .zero
    @State private var cardZoomScale: CGFloat = 1.0
    @State private var hasTriggeredThresholdTick: Bool = false
    @State private var transitioningAssetID: String? = nil

    private let horizontalSwipeThreshold: CGFloat = 95
    private let verticalSwipeThreshold: CGFloat = 105

    var body: some View {
        ZStack {
            NordicCanvasBackground()

            VStack(spacing: 12) {
                topStatusHeader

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
                            .scaleEffect(0.96)
                            .opacity(0.38)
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
                        .rotationEffect(.degrees(Double(dragOffset.width / 24.0)))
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
                                    withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
                                        cardZoomScale = 1.0
                                    }
                                }
                        )
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 14)

                    if let cluster = session.availableMomentCluster {
                        momentArenaPromptPill(cluster: cluster)
                    }

                    bottomFloatingGlassDock
                } else {
                    emptyOrCompletedStateView
                }
            }
            .padding(.bottom, isEmbeddedInTab ? 14 : 10)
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
        .sheet(isPresented: $session.showSprintMilestone) {
            sprintMilestoneSheet
                .presentationDetents([.medium])
        }
    }

    // MARK: - 顶栏：简洁标题进度 + 雾面玻璃透视开关与撤回钮（全控件 >= 44pt 触控热区）

    private var topStatusHeader: some View {
        HStack(spacing: 10) {
            if !isEmbeddedInTab {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.callout.weight(.medium))
                        .foregroundColor(PPTheme.textPrimary)
                        .frame(width: 44, height: 44)
                        .frostedGlassCard(cornerRadius: 22, rimOpacity: 0.20, interactive: true)
                }
                .accessibilityLabel("返回上一页")
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(session.scope.navigationTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(PPTheme.textPrimary)
                HStack(spacing: 6) {
                    Text(session.progressText)
                        .font(.caption2.monospacedDigit())
                        .foregroundColor(PPTheme.textSecondary)
                    Text("· 本组 \(session.sprintStepCount % session.sprintGoal)/\(session.sprintGoal)")
                        .font(.caption2.monospacedDigit())
                        .foregroundColor(PPTheme.frostBlue)
                }
            }
            .accessibilityElement(children: .combine)

            Spacer()

            Button {
                session.isXRayEnabled.toggle()
                HapticEngine.shared.thresholdTick()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "viewfinder")
                        .font(.caption.weight(.medium))
                    Text("信息")
                        .font(.caption.weight(.medium))
                }
                .foregroundColor(session.isXRayEnabled ? Color(red: 0.05, green: 0.07, blue: 0.10) : PPTheme.textSecondary)
                .padding(.horizontal, 13)
                .frame(minHeight: 38)
                .background {
                    if session.isXRayEnabled {
                        Capsule().fill(PPTheme.iceSilver)
                    } else {
                        Capsule().fill(.ultraThinMaterial)
                    }
                }
                .overlay(
                    Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6)
                )
            }
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityIdentifier("deck_xray_btn")
            .accessibilityLabel(session.isXRayEnabled ? "隐藏照片详情信息条" : "显示照片详情信息条")

            Button {
                guard transitioningAssetID == nil else { return }
                withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                    dragOffset = .zero
                    session.undoLastStep()
                }
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.callout.weight(.medium))
                    .foregroundColor((ledger.undoStack.isEmpty || transitioningAssetID != nil) ? PPTheme.textMuted.opacity(0.45) : PPTheme.textPrimary)
                    .frame(width: 44, height: 44)
                    .frostedGlassCard(cornerRadius: 22, rimOpacity: 0.18, interactive: true)
            }
            .disabled(ledger.undoStack.isEmpty || transitioningAssetID != nil)
            .accessibilityIdentifier("deck_undo_btn")
            .accessibilityLabel("撤回上一张审阅操作")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    // MARK: - 四向拖拽手势判定（含防连跳资产 ID 互斥锁）

    private var cardDragGesture: some Gesture {
        DragGesture(minimumDistance: 10)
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
                guard transitioningAssetID == nil, let activeID = session.currentStub?.id else { return }
                hasTriggeredThresholdTick = false
                let dx = value.translation.width
                let dy = value.translation.height

                if dx > horizontalSwipeThreshold {
                    transitioningAssetID = activeID
                    withAnimation(.easeOut(duration: 0.16)) {
                        dragOffset = CGSize(width: 460, height: dy * 0.5)
                    }
                    commitAndResetOffset(expectedAssetID: activeID) {
                        session.decideKeepCurrent()
                    }
                } else if dx < -horizontalSwipeThreshold {
                    transitioningAssetID = activeID
                    withAnimation(.easeOut(duration: 0.16)) {
                        dragOffset = CGSize(width: -460, height: dy * 0.5)
                    }
                    commitAndResetOffset(expectedAssetID: activeID) {
                        session.decideStageTrashCurrent()
                    }
                } else if dy > verticalSwipeThreshold && abs(dx) < horizontalSwipeThreshold {
                    transitioningAssetID = activeID
                    withAnimation(.easeOut(duration: 0.16)) {
                        dragOffset = CGSize(width: dx * 0.3, height: 520)
                    }
                    commitAndResetOffset(expectedAssetID: activeID) {
                        session.decideFreezeIceboxCurrent()
                    }
                } else if dy < -verticalSwipeThreshold && abs(dx) < horizontalSwipeThreshold {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.78)) {
                        dragOffset = .zero
                    }
                    Task {
                        await session.toggleFavoriteOnCurrent()
                    }
                } else {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.78)) {
                        dragOffset = .zero
                    }
                }
            }
    }

    private func commitAndResetOffset(expectedAssetID: String, _ action: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            dragOffset = .zero
            if session.currentStub?.id == expectedAssetID {
                action()
            }
            transitioningAssetID = nil
        }
    }

    // MARK: - 手势方向雾面玻璃印章

    @ViewBuilder
    private var gestureIntentStamp: some View {
        let dx = dragOffset.width
        let dy = dragOffset.height

        if dx > 40 {
            IntentBadgeView(text: "保留", icon: "checkmark", color: PPTheme.keepMint)
                .opacity(min(1.0, Double((dx - 30) / 75.0)))
        } else if dx < -40 {
            IntentBadgeView(text: "移入暂存箱", icon: "archivebox", color: PPTheme.trashRose)
                .opacity(min(1.0, Double((-dx - 30) / 75.0)))
        } else if dy > 45 {
            IntentBadgeView(text: "冰封 \(Int(permissions.iceboxCooldownHours))h", icon: "snowflake", color: PPTheme.frostBlue)
                .opacity(min(1.0, Double((dy - 35) / 80.0)))
        } else if dy < -45 {
            IntentBadgeView(text: "切换收藏", icon: "heart.fill", color: PPTheme.iceSilver)
                .opacity(min(1.0, Double((-dy - 35) / 80.0)))
        }
    }

    // MARK: - 同刻连拍比选雾面胶囊

    private func momentArenaPromptPill(cluster: MomentCluster) -> some View {
        Button {
            session.openMomentArena()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "square.split.1x2")
                    .font(.caption.weight(.medium))
                    .foregroundColor(PPTheme.frostBlue)
                Text("同刻连拍 \(cluster.count) 张  ·  双图同步放大对比")
                    .font(.caption.weight(.medium))
                    .foregroundColor(PPTheme.textPrimary)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.medium))
                    .foregroundColor(PPTheme.textSecondary)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .frostedGlassCard(cornerRadius: 22, rimOpacity: 0.24, interactive: true)
        }
        .accessibilityIdentifier("deck_arena_pill")
        .accessibilityLabel("检测到同刻连拍 \(cluster.count) 张，点击进入双图同步放大对比")
    }

    // MARK: - 底部一体化悬浮雾面玻璃操作坞（iOS 26 原生 GlassEffectContainer 光学融合）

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
        HStack(spacing: 6) {
            GlassDockButton(
                title: "待删",
                hint: "左滑",
                icon: "trash",
                tint: PPTheme.trashRose,
                identifier: "dock_trash_btn",
                accessibilityTitle: "移入暂存箱待删"
            ) {
                guard transitioningAssetID == nil else { return }
                session.decideStageTrashCurrent()
            }

            GlassDockButton(
                title: "冰盒",
                hint: "下滑",
                icon: "snowflake",
                tint: PPTheme.frostBlue,
                identifier: "dock_icebox_btn",
                accessibilityTitle: "暂存犹豫冰盒沉淀"
            ) {
                guard transitioningAssetID == nil else { return }
                session.decideFreezeIceboxCurrent()
            }

            GlassDockButton(
                title: session.currentStub?.isFavorite == true ? "已藏" : "收藏",
                hint: "上滑",
                icon: session.currentStub?.isFavorite == true ? "heart.fill" : "heart",
                tint: session.currentStub?.isFavorite == true ? PPTheme.trashRose : PPTheme.textSecondary,
                identifier: "dock_fav_btn",
                accessibilityTitle: session.currentStub?.isFavorite == true ? "取消系统相册收藏" : "加入系统相册收藏"
            ) {
                guard transitioningAssetID == nil else { return }
                Task { await session.toggleFavoriteOnCurrent() }
            }

            GlassDockButton(
                title: "保留",
                hint: "右滑",
                icon: "checkmark",
                tint: PPTheme.keepMint,
                isPrimary: true,
                identifier: "dock_keep_btn",
                accessibilityTitle: "确认保留当前照片"
            ) {
                guard transitioningAssetID == nil else { return }
                session.decideKeepCurrent()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frostedGlassCard(cornerRadius: 26, rimOpacity: 0.24)
    }

    // MARK: - 审阅完成视图

    private var emptyOrCompletedStateView: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "checkmark.circle")
                .font(.largeTitle.weight(.light))
                .foregroundColor(PPTheme.iceSilver)
                .accessibilityHidden(true)

            Text("当前列表已全部审阅完毕")
                .font(.title3.weight(.semibold))
                .foregroundColor(PPTheme.textPrimary)

            Text("所有淘汰照片均安全存放在暂存箱中，你可前往核对并释放存储空间。")
                .font(.footnote)
                .foregroundColor(PPTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 38)

            HStack(spacing: 12) {
                if ledger.stagedTrash.count > 0 {
                    Button {
                        onJumpToTrash()
                    } label: {
                        Text("前往暂存箱 (\(ledger.stagedTrash.count))")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(Color(red: 0.05, green: 0.07, blue: 0.10))
                            .padding(.horizontal, 20)
                            .frame(minHeight: 46)
                            .background(PPTheme.iceSilver, in: Capsule())
                    }
                }

                if !isEmbeddedInTab {
                    Button {
                        dismiss()
                    } label: {
                        Text("返回总览")
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(PPTheme.textPrimary)
                            .padding(.horizontal, 20)
                            .frame(minHeight: 46)
                            .frostedGlassCard(cornerRadius: 23, rimOpacity: 0.20, interactive: true)
                    }
                } else {
                    Button {
                        session.rebuildQueue()
                    } label: {
                        Text("刷新列表")
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(PPTheme.textPrimary)
                            .padding(.horizontal, 20)
                            .frame(minHeight: 46)
                            .frostedGlassCard(cornerRadius: 23, rimOpacity: 0.20, interactive: true)
                    }
                }
            }
            Spacer()
        }
    }

    // MARK: - 30 张阶段小结弹窗

    private var sprintMilestoneSheet: some View {
        ZStack {
            NordicCanvasBackground()

            VStack(spacing: 20) {
                Image(systemName: "sparkles")
                    .font(.largeTitle.weight(.light))
                    .foregroundColor(PPTheme.iceSilver)
                    .padding(.top, 22)
                    .accessibilityHidden(true)

                Text("已完成一组 30 张审阅")
                    .font(.title3.weight(.semibold))
                    .foregroundColor(PPTheme.textPrimary)

                Text("本轮累计审阅 \(session.sprintStepCount) 张，暂存箱当前共 \(ledger.stagedTrash.count) 张待清理（预计可释放 **\(ByteFormatterUtil.format(bytes: ledger.stagedTotalBytes))**）。")
                    .font(.subheadline)
                    .foregroundColor(PPTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 26)

                VStack(spacing: 12) {
                    Button {
                        session.showSprintMilestone = false
                    } label: {
                        Text("继续下一组 30 张")
                            .font(.headline)
                            .foregroundColor(Color(red: 0.05, green: 0.07, blue: 0.10))
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(PPTheme.iceSilver, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    }

                    if ledger.stagedTrash.count > 0 {
                        Button {
                            session.showSprintMilestone = false
                            onJumpToTrash()
                        } label: {
                            Text("去暂存箱核对并清理")
                                .font(.subheadline.weight(.medium))
                                .foregroundColor(PPTheme.textPrimary)
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .frostedGlassCard(cornerRadius: 15, rimOpacity: 0.20, interactive: true)
                        }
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
                .font(.callout.weight(.semibold))
            Text(text)
                .font(.headline.weight(.semibold))
        }
        .foregroundColor(color)
        .padding(.horizontal, 20)
        .padding(.vertical, 11)
        .photoOverlayFrost(cornerRadius: 24, rimOpacity: 0.28)
        .overlay(
            Capsule()
                .strokeBorder(color.opacity(0.75), lineWidth: 1.2)
        )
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
                    .font(.body.weight(isPrimary ? .semibold : .medium))
                    .foregroundColor(tint)
                    .frame(height: 22)

                Text(title)
                    .font(.caption.weight(isPrimary ? .semibold : .medium))
                    .foregroundColor(PPTheme.textPrimary)

                Text(hint)
                    .font(.caption2)
                    .foregroundColor(PPTheme.textMuted)
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            .padding(.vertical, 5)
            .background {
                if isPrimary {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(tint.opacity(0.14))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(tint.opacity(0.32), lineWidth: 0.6)
                        )
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier(identifier)
        .accessibilityLabel("\(accessibilityTitle)（也可\(hint)操作）")
    }
}
