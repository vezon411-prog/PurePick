import SwiftUI
import Photos
import UIKit

/// 单趟 O(N) 聚合的首页统计快照
private struct DashboardSummary {
    var unreviewedTotal: Int = 0
    var screenshotsCount: Int = 0
    var highMPOrVideoCount: Int = 0
    var livePhotosCount: Int = 0
    var unreviewedByMonth: [String: Int] = [:]
    var pendingClusters: [MomentCluster] = []

    func count(for lens: FilterLens) -> Int {
        switch lens {
        case .allUnreviewed:
            return unreviewedTotal
        case .screenshotsOnly:
            return screenshotsCount
        case .videosAndHighMP:
            return highMPOrVideoCount
        case .livePhotosOnly:
            return livePhotosCount
        case .randomSprint30:
            return unreviewedTotal
        }
    }
}

struct HomeDashboardView: View {
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var ledger: DecisionLedgerStore
    @ObservedObject var permissions: DevicePermissionManager
    @Binding var selectedTab: MainTab

    @State private var presentedScope: SessionScope?
    @State private var selectedArenaCluster: MomentCluster?
    @State private var showSettingsSheet: Bool = false
    @State private var cachedSummary: DashboardSummary = DashboardSummary()

    private var isDashboardVisible: Bool {
        selectedTab == .dashboard && presentedScope == nil && selectedArenaCluster == nil
    }

    private func refreshSummaryIfVisible() {
        guard isDashboardVisible else { return }
        cachedSummary = makeSummary()
    }

    private func makeSummary() -> DashboardSummary {
        var summary = DashboardSummary()
        for stub in library.allStubs where ledger.isUnreviewed(stub.id) {
            summary.unreviewedTotal += 1
            summary.unreviewedByMonth[stub.yearMonthKey, default: 0] += 1
            if stub.mediaKind == .screenshot {
                summary.screenshotsCount += 1
            }
            if stub.isHighPixelOrVideo {
                summary.highMPOrVideoCount += 1
            }
            if stub.mediaKind == .livePhoto {
                summary.livePhotosCount += 1
            }
        }
        summary.pendingClusters = library.momentClusters.compactMap { cluster in
            let remaining = cluster.assets.filter { ledger.isUnreviewed($0.id) }
            guard remaining.count >= 2 else { return nil }
            return MomentCluster(id: cluster.id, assets: remaining, startDate: cluster.startDate)
        }
        return summary
    }

    var body: some View {
        let summary = cachedSummary

        NavigationStack {
            ZStack {
                NordicCanvasBackground()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 24) {
                        if library.isLimitedAccess {
                            limitedAccessBanner
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }

                        heroStatsCard(unreviewedTotal: summary.unreviewedTotal)

                        ScreenshotQuickCleanCard(
                            library: library,
                            ledger: ledger,
                            showWhenEmpty: true,
                            onJumpToTrash: {
                                withAnimation(PPTheme.springSmooth) {
                                    selectedTab = .trashVault
                                }
                            }
                        )

                        miniGamesPromoBanner

                        lensSection(summary: summary)

                        if !summary.pendingClusters.isEmpty {
                            momentArenaSection(clusters: summary.pendingClusters)
                                .transition(.opacity)
                        }

                        monthSlicesSection(unreviewedByMonth: summary.unreviewedByMonth)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                    .animation(PPTheme.springSmooth, value: summary.unreviewedTotal)
                }
            }
            .navigationTitle("相册整理")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    if library.isIndexing {
                        ProgressView()
                            .tint(PPTheme.accentBlue)
                            .frame(width: 44, height: 44)
                            .accessibilityLabel("正在读取本地相册")
                    } else {
                        Button {
                            HapticEngine.shared.thresholdTick()
                            Task { await library.reloadLibraryIndex() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.body.weight(.medium))
                                .foregroundColor(PPTheme.accentBlue)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .accessibilityLabel("刷新本地相册")
                    }

                    Button {
                        HapticEngine.shared.thresholdTick()
                        showSettingsSheet = true
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.body.weight(.medium))
                            .foregroundColor(PPTheme.accentBlue)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityIdentifier("dashboard_settings_btn")
                    .accessibilityLabel("打开设置与权限")
                }
            }
            .sheet(isPresented: $showSettingsSheet) {
                PermissionsSettingsSheet(
                    library: library,
                    ledger: ledger,
                    permissions: permissions
                )
            }
            .fullScreenCover(item: $presentedScope) { scope in
                NavigationStack {
                    SwipeDeckContainerView(
                        scope: scope,
                        library: library,
                        ledger: ledger,
                        permissions: permissions,
                        isEmbeddedInTab: false,
                        onJumpToTrash: {
                            presentedScope = nil
                            withAnimation(PPTheme.springSmooth) {
                                selectedTab = .trashVault
                            }
                        }
                    )
                }
            }
            .fullScreenCover(item: $selectedArenaCluster) { cluster in
                ArenaDuelView(cluster: cluster, library: library, ledger: ledger)
            }
            .onAppear {
                cachedSummary = makeSummary()
            }
            .onChange(of: selectedTab) { newTab in
                if newTab == .dashboard {
                    cachedSummary = makeSummary()
                }
            }
            .onChange(of: presentedScope) { newScope in
                if newScope == nil && selectedTab == .dashboard {
                    cachedSummary = makeSummary()
                }
            }
            .onChange(of: selectedArenaCluster) { newCluster in
                if newCluster == nil && selectedTab == .dashboard {
                    cachedSummary = makeSummary()
                }
            }
            .onChange(of: library.allStubs.count) { _ in
                refreshSummaryIfVisible()
            }
            .onChange(of: ledger.keptIDs.count) { _ in
                refreshSummaryIfVisible()
            }
            .onChange(of: ledger.stagedTrash.count) { _ in
                refreshSummaryIfVisible()
            }
            .onChange(of: ledger.icebox.count) { _ in
                refreshSummaryIfVisible()
            }
        }
    }

    // MARK: - 受限相册提示条

    private var limitedAccessBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "photo.badge.plus")
                .font(.title3)
                .foregroundColor(PPTheme.accentBlue)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("当前只授权了部分照片")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(PPTheme.textPrimary)
                Text("随时可以添加更多需要整理的照片")
                    .font(.caption)
                    .foregroundColor(PPTheme.textSecondary)
            }
            Spacer()
            Button {
                library.presentLimitedLibraryPicker()
            } label: {
                Text("添加照片")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 14)
                    .frame(minHeight: 34)
                    .background(PPTheme.accentBlue, in: Capsule())
                    .foregroundColor(.white)
            }
            .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 17))
            .frame(minWidth: 44, minHeight: 44)
        }
        .padding(14)
        .frostedGlassCard(cornerRadius: 18)
    }

    // MARK: - 顶部 App Store Today 风格总览卡片

    private func heroStatsCard(unreviewedTotal: Int) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("累计释放空间")
                        .font(.footnote.weight(.medium))
                        .foregroundColor(PPTheme.textSecondary)
                    Text(ByteFormatterUtil.format(bytes: ledger.stats.totalFreedBytes))
                        .font(.largeTitle.weight(.bold))
                        .monospacedDigit()
                        .foregroundColor(PPTheme.textPrimary)
                        .numericRollTransition()
                }
                .accessibilityElement(children: .combine)

                Spacer()

                if ledger.stagedTrash.count > 0 {
                    Button {
                        withAnimation(PPTheme.springSmooth) {
                            selectedTab = .trashVault
                        }
                    } label: {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("待删清单")
                                .font(.caption2.weight(.medium))
                                .foregroundColor(PPTheme.deleteRed.opacity(0.85))
                            Text("\(ledger.stagedTrash.count) 张 · \(ByteFormatterUtil.format(bytes: ledger.stagedTotalBytes))")
                                .font(.caption.weight(.bold))
                                .monospacedDigit()
                                .foregroundColor(PPTheme.deleteRed)
                                .numericRollTransition()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(minHeight: 44)
                        .background(PPTheme.deleteRed.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 12))
                    .transition(.scale.combined(with: .opacity))
                    .accessibilityLabel("查看待删清单，共 \(ledger.stagedTrash.count) 张")
                }
            }

            Divider()

            HStack {
                StatMetricItem(title: "未整理", value: "\(unreviewedTotal)", tint: PPTheme.accentBlue)
                Spacer()
                StatMetricItem(title: "已整理", value: "\(ledger.stats.totalReviewedCount)", tint: PPTheme.keepGreen)
                Spacer()
                StatMetricItem(title: "待定", value: "\(ledger.icebox.count)", tint: PPTheme.pendingIndigo)
                Spacer()
                StatMetricItem(title: "已清理", value: "\(ledger.stats.totalPurgedCount)", tint: PPTheme.textPrimary)
            }
        }
        .padding(20)
        .frostedGlassCard(cornerRadius: 22)
    }

    // MARK: - 趣味挑图小游戏快捷横幅（App Store Arcade 卡片风格）

    private var miniGamesPromoBanner: some View {
        Button {
            HapticEngine.shared.thresholdTick()
            withAnimation(PPTheme.springSmooth) {
                selectedTab = .miniGames
            }
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [PPTheme.accentBlue, Color(uiColor: .systemIndigo)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 48, height: 48)
                    Image(systemName: "gamecontroller.fill")
                        .font(.title3)
                        .foregroundColor(.white)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("选择困难？试试 10 种趣味小游戏")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(PPTheme.textPrimary)
                    Text("抛硬币 · 大转盘 · 八强淘汰赛 · 盲盒刮刮卡 · 解压戳泡泡")
                        .font(.caption)
                        .foregroundColor(PPTheme.textSecondary)
                        .lineLimit(1)
                }

                Spacer()

                Text("去玩")
                    .font(.caption.weight(.bold))
                    .foregroundColor(PPTheme.accentBlue)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 32)
                    .background(PPTheme.accentBlue.opacity(0.12), in: Capsule())
            }
            .padding(16)
            .frostedGlassCard(cornerRadius: 20)
        }
        .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 20))
        .accessibilityIdentifier("dashboard_minigames_banner")
    }

    // MARK: - 按类型挑选（App Store 悬浮白卡 + 柔和回弹动效）

    private func lensSection(summary: DashboardSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("按类型挑选")
                    .font(.title3.weight(.bold))
                    .foregroundColor(PPTheme.textPrimary)
                Spacer()
                Text("只帮你分类 · 不自动删")
                    .font(.caption)
                    .foregroundColor(PPTheme.textSecondary)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(FilterLens.allCases) { lens in
                    let count = summary.count(for: lens)
                    Button {
                        HapticEngine.shared.thresholdTick()
                        presentedScope = .lens(lens)
                    } label: {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                ZStack {
                                    Circle()
                                        .fill(lens.accentColor.opacity(0.14))
                                        .frame(width: 34, height: 34)
                                    Image(systemName: lens.iconName)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(lens.accentColor)
                                }
                                Spacer()
                                Text("\(count)")
                                    .font(.subheadline.monospacedDigit().weight(.bold))
                                    .foregroundColor(count > 0 ? lens.accentColor : PPTheme.textMuted)
                                    .numericRollTransition()
                            }

                            VStack(alignment: .leading, spacing: 3) {
                                Text(lens.title)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundColor(PPTheme.textPrimary)
                                Text(lens.subtitle)
                                    .font(.caption)
                                    .foregroundColor(PPTheme.textSecondary)
                                    .lineLimit(1)
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
                        .frostedGlassCard(cornerRadius: 20)
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 20))
                    .disabled(count == 0)
                    .opacity(count == 0 ? 0.48 : 1.0)
                    .accessibilityLabel("\(lens.title)，共 \(count) 张未整理")
                }
            }
        }
    }

    // MARK: - 相似连拍对比

    private func momentArenaSection(clusters: [MomentCluster]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("相似连拍对比")
                    .font(.title3.weight(.bold))
                    .foregroundColor(PPTheme.textPrimary)
                Spacer()
                Text("\(clusters.count) 组可挑")
                    .font(.footnote.weight(.medium))
                    .foregroundColor(PPTheme.accentBlue)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(clusters.prefix(20)) { cluster in
                        Button {
                            HapticEngine.shared.thresholdTick()
                            selectedArenaCluster = cluster
                        } label: {
                            HStack(spacing: 12) {
                                AsyncThumbnailSquare(assetID: cluster.assets[0].id, library: library, size: 54)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(cluster.titleText)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(PPTheme.textPrimary)
                                    Text("上下大图同步放大挑最好的一张")
                                        .font(.caption)
                                        .foregroundColor(PPTheme.accentBlue)
                                }
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(PPTheme.textMuted)
                            }
                            .padding(12)
                            .frame(minHeight: 72)
                            .frostedGlassCard(cornerRadius: 18)
                        }
                        .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 18))
                        .accessibilityLabel("\(cluster.titleText)，点击进入双图放大对比")
                    }
                }
            }
        }
    }

    // MARK: - 按月份整理

    private func monthSlicesSection(unreviewedByMonth: [String: Int]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("按月份整理")
                .font(.title3.weight(.bold))
                .foregroundColor(PPTheme.textPrimary)

            if library.monthSlices.isEmpty {
                Text(library.isIndexing ? "正在读取手机相册…" : "暂无可整理照片")
                    .font(.subheadline)
                    .foregroundColor(PPTheme.textSecondary)
                    .padding(.vertical, 24)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(library.monthSlices) { slice in
                        let unreviewed = unreviewedByMonth[slice.id, default: 0]
                        let reviewed = max(0, slice.totalCount - unreviewed)
                        let progress = slice.totalCount > 0 ? Double(reviewed) / Double(slice.totalCount) : 1.0

                        Button {
                            if unreviewed > 0 {
                                HapticEngine.shared.thresholdTick()
                                presentedScope = .month(slice)
                            }
                        } label: {
                            HStack(spacing: 14) {
                                if let coverID = slice.assetIDs.first {
                                    AsyncThumbnailSquare(assetID: coverID, library: library, size: 52)
                                }

                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text(slice.displayTitle)
                                            .font(.body.weight(.semibold))
                                            .foregroundColor(PPTheme.textPrimary)
                                        Spacer()
                                        if unreviewed == 0 {
                                            Text("已整理完 ✓")
                                                .font(.caption.weight(.bold))
                                                .foregroundColor(PPTheme.keepGreen)
                                        } else {
                                            Text("还剩 \(unreviewed) / \(slice.totalCount) 张")
                                                .font(.caption.monospacedDigit().weight(.medium))
                                                .foregroundColor(PPTheme.textSecondary)
                                                .numericRollTransition()
                                        }
                                    }

                                    ProgressView(value: progress)
                                        .tint(unreviewed == 0 ? PPTheme.keepGreen : PPTheme.accentBlue)
                                }
                            }
                            .padding(14)
                            .frame(minHeight: 74)
                            .matteGlassRow(cornerRadius: 18)
                        }
                        .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 18))
                        .disabled(unreviewed == 0)
                        .accessibilityLabel("\(slice.displayTitle)，还剩 \(unreviewed) 张未整理")
                    }
                }
            }
        }
    }
}

private struct StatMetricItem: View {
    let title: String
    let value: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundColor(PPTheme.textSecondary)
            Text(value)
                .font(.headline.monospacedDigit().weight(.bold))
                .foregroundColor(tint)
                .numericRollTransition()
        }
        .accessibilityElement(children: .combine)
    }
}

/// 异步缩略图组件
struct AsyncThumbnailSquare: View {
    let assetID: String
    @ObservedObject var library: PhotoLibraryService
    var size: CGFloat = 56

    @State private var image: UIImage?
    @State private var reqID: PHImageRequestID?

    var body: some View {
        ZStack {
            Color.primary.opacity(0.06)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .accessibilityHidden(true)
        .task(id: assetID) {
            library.cancelImageRequest(reqID)
            let px = size * min(3.0, UIScreen.main.scale)
            reqID = library.requestProgressiveImage(
                for: assetID,
                targetSize: CGSize(width: px, height: px)
            ) { img, _ in
                if let img {
                    self.image = img
                }
            }
        }
        .onDisappear {
            library.cancelImageRequest(reqID)
            reqID = nil
        }
    }
}
