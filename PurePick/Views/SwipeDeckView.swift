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

/// 四向手势自主精筛主舞台（右滑保留、左滑入暂存箱、下滑入24h冰盒、上滑切换系统收藏）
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
            Color(red: 0.04, green: 0.05, blue: 0.08)
                .ignoresSafeArea()

            VStack(spacing: 12) {
                topStatusHeader

                if let current = session.currentStub {
                    ZStack {
                        // 下一张底层预备卡片
                        if let next = session.nextStub {
                            SingleAssetStageCard(
                                stub: next,
                                xray: nil,
                                showXRay: false,
                                library: library,
                                isForegroundCard: false
                            )
                            .scaleEffect(0.95)
                            .opacity(0.45)
                            .allowsHitTesting(false)
                        }

                        // 当前主裁决卡片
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
                        .rotationEffect(.degrees(Double(dragOffset.width / 22.0)))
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
                                    withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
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

                    bottomThumbActionDock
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

    // MARK: - 顶栏：进度、微冲刺环、X-Ray 开关与一键撤销

    private var topStatusHeader: some View {
        HStack(spacing: 12) {
            if !isEmbeddedInTab {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                        .background(Color.white.opacity(0.09), in: Circle())
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(session.scope.navigationTitle)
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(.white)
                HStack(spacing: 6) {
                    Text(session.progressText)
                        .font(.caption2.monospacedDigit())
                        .foregroundColor(.white.opacity(0.7))
                    Text("· 冲刺 \(session.sprintStepCount % session.sprintGoal)/\(session.sprintGoal)")
                        .font(.caption2)
                        .foregroundColor(Color(red: 0.18, green: 0.90, blue: 0.62))
                }
            }

            Spacer()

            Button {
                session.isXRayEnabled.toggle()
                HapticEngine.shared.thresholdTick()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "viewfinder")
                    Text("X-Ray")
                }
                .font(.caption.weight(.bold))
                .foregroundColor(session.isXRayEnabled ? .black : .white.opacity(0.8))
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    session.isXRayEnabled
                        ? Color(red: 1.0, green: 0.82, blue: 0.40)
                        : Color.white.opacity(0.09),
                    in: Capsule()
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
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor((ledger.undoStack.isEmpty || transitioningAssetID != nil) ? .white.opacity(0.25) : .white)
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.09), in: Circle())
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

    // MARK: - 手势方向视觉印章

    @ViewBuilder
    private var gestureIntentStamp: some View {
        let dx = dragOffset.width
        let dy = dragOffset.height

        if dx > 40 {
            IntentBadgeView(
                text: "保留此帧 KEEP",
                icon: "checkmark.circle.fill",
                color: Color(red: 0.18, green: 0.90, blue: 0.62)
            )
            .opacity(min(1.0, Double((dx - 30) / 75.0)))
        } else if dx < -40 {
            IntentBadgeView(
                text: "入暂存箱 TRASH",
                icon: "trash.fill",
                color: Color(red: 1.0, green: 0.36, blue: 0.44)
            )
            .opacity(min(1.0, Double((-dx - 30) / 75.0)))
        } else if dy > 45 {
            IntentBadgeView(
                text: "冰封 24H 冷却",
                icon: "snowflake",
                color: Color(red: 0.35, green: 0.78, blue: 0.98)
            )
            .opacity(min(1.0, Double((dy - 35) / 80.0)))
        } else if dy < -45 {
            IntentBadgeView(
                text: "切换系统收藏",
                icon: "heart.fill",
                color: Color(red: 1.0, green: 0.82, blue: 0.40)
            )
            .opacity(min(1.0, Double((-dy - 35) / 80.0)))
        }
    }

    // MARK: - 同刻连拍擂台唤醒胶囊

    private func momentArenaPromptPill(cluster: MomentCluster) -> some View {
        Button {
            session.openMomentArena()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "crown.fill")
                    .foregroundColor(Color(red: 1.0, green: 0.82, blue: 0.40))
                Text("检测到同刻连拍 \(cluster.count) 张 · 开启同步缩放擂台 PK")
                    .font(.caption.weight(.bold))
                    .foregroundColor(.white)
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.caption2)
                    .foregroundColor(Color(red: 1.0, green: 0.82, blue: 0.40))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                Color(red: 0.16, green: 0.15, blue: 0.10),
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .stroke(Color(red: 1.0, green: 0.82, blue: 0.40).opacity(0.55), lineWidth: 1)
            )
        }
    }

    // MARK: - 底部单手人体工学拇指操作坞

    private var bottomThumbActionDock: some View {
        HStack(spacing: 16) {
            ThumbActionButton(
                title: "暂存待删",
                subtitle: "左滑",
                icon: "trash.fill",
                tint: Color(red: 1.0, green: 0.36, blue: 0.44)
            ) {
                guard transitioningAssetID == nil else { return }
                session.decideStageTrashCurrent()
            }

            ThumbActionButton(
                title: "冰盒24h",
                subtitle: "下滑",
                icon: "snowflake",
                tint: Color(red: 0.35, green: 0.78, blue: 0.98)
            ) {
                guard transitioningAssetID == nil else { return }
                session.decideFreezeIceboxCurrent()
            }

            ThumbActionButton(
                title: session.currentStub?.isFavorite == true ? "已收藏" : "收藏",
                subtitle: "上滑",
                icon: session.currentStub?.isFavorite == true ? "heart.fill" : "heart",
                tint: Color(red: 1.0, green: 0.82, blue: 0.40)
            ) {
                guard transitioningAssetID == nil else { return }
                Task { await session.toggleFavoriteOnCurrent() }
            }

            ThumbActionButton(
                title: "保留此帧",
                subtitle: "右滑",
                icon: "checkmark",
                tint: Color(red: 0.18, green: 0.90, blue: 0.62)
            ) {
                guard transitioningAssetID == nil else { return }
                session.decideKeepCurrent()
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 2)
    }

    // MARK: - 刷完/空列表反馈视图

    private var emptyOrCompletedStateView: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "sparkles")
                .font(.system(size: 52))
                .foregroundColor(Color(red: 0.18, green: 0.90, blue: 0.62))

            Text("当前切片已全部审阅完毕")
                .font(.title3.weight(.bold))
                .foregroundColor(.white)

            Text("每一张去留都经过了你的亲手确认。若暂存保险箱中有待清理照片，可前往二次核验释放空间。")
                .font(.footnote)
                .foregroundColor(.white.opacity(0.68))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)

            HStack(spacing: 12) {
                if ledger.stagedTrash.count > 0 {
                    Button {
                        onJumpToTrash()
                    } label: {
                        Text("去暂存箱核验 (\(ledger.stagedTrash.count) 张)")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(.black)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 12)
                            .background(Color(red: 0.18, green: 0.90, blue: 0.62), in: Capsule())
                    }
                }

                if !isEmbeddedInTab {
                    Button {
                        dismiss()
                    } label: {
                        Text("返回精筛台")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 12)
                            .background(Color.white.opacity(0.12), in: Capsule())
                    }
                } else {
                    Button {
                        session.rebuildQueue()
                    } label: {
                        Text("刷新待审队列")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 12)
                            .background(Color.white.opacity(0.12), in: Capsule())
                    }
                }
            }
            Spacer()
        }
    }

    // MARK: - 30 帧微冲刺达成战报弹窗

    private var sprintMilestoneSheet: some View {
        VStack(spacing: 20) {
            Image(systemName: "flag.checkered.2.crossed")
                .font(.system(size: 42))
                .foregroundColor(Color(red: 0.18, green: 0.90, blue: 0.62))
                .padding(.top, 16)

            Text("达成一组 30 帧微冲刺！")
                .font(.title3.weight(.bold))
                .foregroundColor(.white)

            Text("本轮已亲手审阅 \(session.sprintStepCount) 张照片，当前暂存保险箱累计待释放 **\(ByteFormatterUtil.format(bytes: ledger.stagedTotalBytes))**（共 \(ledger.stagedTrash.count) 张）。")
                .font(.subheadline)
                .foregroundColor(.white.opacity(0.75))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            VStack(spacing: 12) {
                Button {
                    session.showSprintMilestone = false
                } label: {
                    Text("手感正热 · 继续下一组 30 帧")
                        .font(.headline)
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color(red: 0.18, green: 0.90, blue: 0.62), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                if ledger.stagedTrash.count > 0 {
                    Button {
                        session.showSprintMilestone = false
                        onJumpToTrash()
                    } label: {
                        Text("先去暂存保险箱核验清理")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
            .padding(.horizontal, 24)
            Spacer()
        }
        .background(Color(red: 0.08, green: 0.09, blue: 0.13).ignoresSafeArea())
    }
}

/// 单张照片/实况/视频展示与 X-Ray 透视卡片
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
                .fill(Color(red: 0.08, green: 0.09, blue: 0.13))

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
                    .tint(.white.opacity(0.7))
            }

            // 顶栏角标：媒体类型、实况播放键、收藏心形与 iCloud 进度
            VStack {
                HStack(spacing: 8) {
                    if stub.mediaKind == .livePhoto && isForegroundCard {
                        Button {
                            triggerLivePhotoPlayback()
                        } label: {
                            Label("实况 LIVE · 点按播放", systemImage: "livephoto.play")
                                .font(.caption2.weight(.bold))
                                .foregroundColor(.black)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color(red: 1.0, green: 0.82, blue: 0.40), in: Capsule())
                        }
                    } else {
                        Label(stub.mediaKind.badgeTitle, systemImage: stub.mediaKind.systemIcon)
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())
                    }

                    if let dur = stub.durationBadge {
                        Text(dur)
                            .font(.caption2.monospacedDigit().weight(.bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())
                    }

                    Spacer()

                    if let cp = cloudProgress, cp < 0.99 {
                        Text("iCloud \(Int(cp * 100))%")
                            .font(.caption2.monospacedDigit())
                            .foregroundColor(.cyan)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())
                    }

                    if stub.isFavorite {
                        Image(systemName: "heart.fill")
                            .foregroundColor(Color(red: 1.0, green: 0.38, blue: 0.48))
                            .padding(7)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                }
                .padding(14)

                Spacer()

                // 底部端侧焦点与体积 X-Ray HUD
                if showXRay && isForegroundCard {
                    xrayHudBar
                        .padding(12)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.white.opacity(0.10), lineWidth: 1)
        )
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
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if let xray {
                        Text(xray.formatBadge)
                            .font(.caption2.weight(.heavy))
                            .foregroundColor(.black)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.9), in: RoundedRectangle(cornerRadius: 5))

                        Text(xray.formattedSize)
                            .font(.caption.weight(.bold))
                            .foregroundColor(xray.isHeavyFile ? .orange : .white)

                        Text("·")
                            .foregroundColor(.white.opacity(0.4))

                        Text(xray.sharpnessHint)
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(
                                xray.sharpnessScore >= 72
                                    ? Color(red: 0.18, green: 0.90, blue: 0.62)
                                    : (xray.sharpnessScore >= 42 ? .white.opacity(0.85) : Color(red: 1.0, green: 0.82, blue: 0.40))
                            )
                    } else {
                        Text("\(stub.resolutionBadge) · 正在端侧透视…")
                            .font(.caption2)
                            .foregroundColor(.white.opacity(0.75))
                    }
                }
                Text("\(stub.formattedCreationDate)  ·  \(stub.resolutionBadge)")
                    .font(.caption2.monospacedDigit())
                    .foregroundColor(.white.opacity(0.62))
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
            Text(text)
        }
        .font(.headline.weight(.heavy))
        .foregroundColor(color)
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(color, lineWidth: 2.5)
        )
    }
}

private struct ThumbActionButton: View {
    let title: String
    let subtitle: String
    let icon: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                ZStack {
                    Circle()
                        .fill(tint.opacity(0.15))
                        .frame(width: 50, height: 50)
                    Image(systemName: icon)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundColor(tint)
                }
                Text(title)
                    .font(.caption2.weight(.bold))
                    .foregroundColor(.white.opacity(0.9))
                Text(subtitle)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(.white.opacity(0.45))
            }
            .frame(maxWidth: .infinity)
        }
    }
}
