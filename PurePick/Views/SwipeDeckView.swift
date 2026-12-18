import SwiftUI
import Photos

/// 包装容器：负责持有 DeckSessionViewModel 生命周期
struct SwipeDeckContainerView: View {
    let scope: SessionScope
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var ledger: DecisionLedgerStore
    let isEmbeddedInTab: Bool
    let onJumpToTrash: () -> Void

    @StateObject private var session: DeckSessionViewModel

    init(
        scope: SessionScope,
        library: PhotoLibraryService,
        ledger: DecisionLedgerStore,
        isEmbeddedInTab: Bool,
        onJumpToTrash: @escaping () -> Void
    ) {
        self.scope = scope
        self.library = library
        self.ledger = ledger
        self.isEmbeddedInTab = isEmbeddedInTab
        self.onJumpToTrash = onJumpToTrash
        _session = StateObject(wrappedValue: DeckSessionViewModel(scope: scope, library: library, ledger: ledger))
    }

    var body: some View {
        SwipeDeckView(
            session: session,
            library: library,
            ledger: ledger,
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
            .padding(.bottom, 10)
        }
        .navigationBarHidden(true)
        .onAppear {
            session.reconcileQueueWithLedger()
        }
        .onChange(of: library.allStubs.count) { _ in
            session.reconcileQueueWithLedger()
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

    // MARK: - 顶栏：简洁标题进度 + 雾面玻璃透视开关与撤回钮

    private var topStatusHeader: some View {
        HStack(spacing: 12) {
            if !isEmbeddedInTab {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(PPTheme.textPrimary)
                        .frame(width: 36, height: 36)
                        .frostedGlassCard(cornerRadius: 18, rimOpacity: 0.20)
                }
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

            Spacer()

            Button {
                session.isXRayEnabled.toggle()
                HapticEngine.shared.thresholdTick()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "viewfinder")
                        .font(.system(size: 12, weight: .medium))
                    Text("信息")
                        .font(.caption.weight(.medium))
                }
                .foregroundColor(session.isXRayEnabled ? Color(red: 0.05, green: 0.07, blue: 0.10) : PPTheme.textSecondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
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

            Button {
                guard transitioningAssetID == nil else { return }
                withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                    dragOffset = .zero
                    session.undoLastStep()
                }
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor((ledger.undoStack.isEmpty || transitioningAssetID != nil) ? PPTheme.textMuted.opacity(0.45) : PPTheme.textPrimary)
                    .frame(width: 36, height: 36)
                    .frostedGlassCard(cornerRadius: 18, rimOpacity: 0.18)
            }
            .disabled(ledger.undoStack.isEmpty || transitioningAssetID != nil)
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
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
            IntentBadgeView(text: "冰封 24h", icon: "snowflake", color: PPTheme.frostBlue)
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
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(PPTheme.frostBlue)
                Text("同刻连拍 \(cluster.count) 张  ·  双图同步放大对比")
                    .font(.caption.weight(.medium))
                    .foregroundColor(PPTheme.textPrimary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(PPTheme.textSecondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .frostedGlassCard(cornerRadius: 20, rimOpacity: 0.24)
        }
    }

    // MARK: - 底部一体化悬浮雾面玻璃操作坞（清晰克制、一眼明了）

    private var bottomFloatingGlassDock: some View {
        HStack(spacing: 6) {
            GlassDockButton(
                title: "待删",
                hint: "左滑",
                icon: "trash",
                tint: PPTheme.trashRose
            ) {
                guard transitioningAssetID == nil else { return }
                session.decideStageTrashCurrent()
            }

            GlassDockButton(
                title: "冰盒",
                hint: "下滑",
                icon: "snowflake",
                tint: PPTheme.frostBlue
            ) {
                guard transitioningAssetID == nil else { return }
                session.decideFreezeIceboxCurrent()
            }

            GlassDockButton(
                title: session.currentStub?.isFavorite == true ? "已藏" : "收藏",
                hint: "上滑",
                icon: session.currentStub?.isFavorite == true ? "heart.fill" : "heart",
                tint: session.currentStub?.isFavorite == true ? PPTheme.trashRose : PPTheme.textSecondary
            ) {
                guard transitioningAssetID == nil else { return }
                Task { await session.toggleFavoriteOnCurrent() }
            }

            GlassDockButton(
                title: "保留",
                hint: "右滑",
                icon: "checkmark",
                tint: PPTheme.keepMint,
                isPrimary: true
            ) {
                guard transitioningAssetID == nil else { return }
                session.decideKeepCurrent()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frostedGlassCard(cornerRadius: 26, rimOpacity: 0.24)
        .padding(.horizontal, 16)
    }

    // MARK: - 审阅完成视图

    private var emptyOrCompletedStateView: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "checkmark.circle")
                .font(.system(size: 46, weight: .light))
                .foregroundColor(PPTheme.iceSilver)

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
                            .padding(.vertical, 12)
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
                            .padding(.vertical, 12)
                            .frostedGlassCard(cornerRadius: 22, rimOpacity: 0.20)
                    }
                } else {
                    Button {
                        session.rebuildQueue()
                    } label: {
                        Text("刷新列表")
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(PPTheme.textPrimary)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 12)
                            .frostedGlassCard(cornerRadius: 22, rimOpacity: 0.20)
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
                    .font(.system(size: 36, weight: .light))
                    .foregroundColor(PPTheme.iceSilver)
                    .padding(.top, 22)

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
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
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
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .frostedGlassCard(cornerRadius: 15, rimOpacity: 0.20)
                        }
                    }
                }
                .padding(.horizontal, 24)
                Spacer()
            }
        }
    }
}

/// 单张照片/实况/视频展示卡片（极简玻璃画框 + 通透磨砂信息浮层）
private struct SingleAssetStageCard: View {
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
            } else {
                ProgressView()
                    .tint(PPTheme.iceSilver.opacity(0.75))
            }

            VStack {
                HStack(spacing: 8) {
                    if stub.mediaKind == .livePhoto && isForegroundCard {
                        Button {
                            triggerLivePhotoPlayback()
                        } label: {
                            Label("实况 · 点按播放", systemImage: "livephoto.play")
                                .font(.caption2.weight(.medium))
                                .foregroundColor(PPTheme.textPrimary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(.ultraThinMaterial, in: Capsule())
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.6))
                        }
                    } else {
                        Label(stub.mediaKind.badgeTitle, systemImage: stub.mediaKind.systemIcon)
                            .font(.caption2.weight(.medium))
                            .foregroundColor(PPTheme.textPrimary.opacity(0.9))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5))
                    }

                    if let dur = stub.durationBadge {
                        Text(dur)
                            .font(.caption2.monospacedDigit().weight(.medium))
                            .foregroundColor(PPTheme.textPrimary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())
                    }

                    Spacer()

                    if let cp = cloudProgress, cp < 0.99 {
                        Text("iCloud \(Int(cp * 100))%")
                            .font(.caption2.monospacedDigit())
                            .foregroundColor(PPTheme.frostBlue)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())
                    }

                    if stub.isFavorite {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 13))
                            .foregroundColor(PPTheme.trashRose)
                            .padding(8)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                }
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
                            .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 5))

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
                    .foregroundColor(PPTheme.textSecondary.opacity(0.78))
            }
            Spacer()
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.6)
        )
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

private struct IntentBadgeView: View {
    let text: String
    let icon: String
    let color: Color

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
            Text(text)
                .font(.headline.weight(.semibold))
        }
        .foregroundColor(color)
        .padding(.horizontal, 20)
        .padding(.vertical, 11)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(color.opacity(0.65), lineWidth: 1.2)
        )
    }
}

private struct GlassDockButton: View {
    let title: String
    let hint: String
    let icon: String
    let tint: Color
    var isPrimary: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: isPrimary ? .semibold : .medium))
                    .foregroundColor(tint)
                    .frame(height: 22)

                Text(title)
                    .font(.caption.weight(isPrimary ? .semibold : .medium))
                    .foregroundColor(PPTheme.textPrimary)

                Text(hint)
                    .font(.system(size: 10))
                    .foregroundColor(PPTheme.textMuted)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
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
        }
    }
}
