import SwiftUI
import Photos
import UIKit

struct HomeDashboardView: View {
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var ledger: DecisionLedgerStore
    @Binding var selectedTab: MainTab

    @State private var presentedScope: SessionScope?
    @State private var selectedArenaCluster: MomentCluster?

    private var unreviewedTotalCount: Int {
        library.allStubs.reduce(0) { count, stub in
            count + (ledger.isUnreviewed(stub.id) ? 1 : 0)
        }
    }

    private var pendingMomentClusters: [MomentCluster] {
        library.momentClusters.compactMap { cluster in
            let remaining = cluster.assets.filter { ledger.isUnreviewed($0.id) }
            guard remaining.count >= 2 else { return nil }
            return MomentCluster(id: cluster.id, assets: remaining, startDate: cluster.startDate)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                NordicCanvasBackground()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 26) {
                        if library.isLimitedAccess {
                            limitedAccessBanner
                        }

                        heroStatsCard

                        lensSection

                        if !pendingMomentClusters.isEmpty {
                            momentArenaSection
                        }

                        monthSlicesSection
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 10)
                    .padding(.bottom, 28)
                }
            }
            .navigationTitle("留帧")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    if library.isIndexing {
                        ProgressView()
                            .tint(PPTheme.iceSilver)
                    } else {
                        Button {
                            Task { await library.reloadLibraryIndex() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(PPTheme.textSecondary)
                        }
                    }
                }
            }
            .fullScreenCover(item: $presentedScope) { scope in
                NavigationStack {
                    SwipeDeckContainerView(
                        scope: scope,
                        library: library,
                        ledger: ledger,
                        isEmbeddedInTab: false,
                        onJumpToTrash: {
                            presentedScope = nil
                            selectedTab = .trashVault
                        }
                    )
                }
            }
            .fullScreenCover(item: $selectedArenaCluster) { cluster in
                ArenaDuelView(cluster: cluster, library: library, ledger: ledger)
            }
        }
    }

    // MARK: - 受限相册提示条

    private var limitedAccessBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "photo.badge.plus")
                .font(.system(size: 18, weight: .medium))
                .foregroundColor(PPTheme.frostBlue)
            VStack(alignment: .leading, spacing: 2) {
                Text("当前仅授权访问部分照片")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(PPTheme.textPrimary)
                Text("可随时添加需要整理的更多照片")
                    .font(.caption2)
                    .foregroundColor(PPTheme.textSecondary)
            }
            Spacer()
            Button("添加照片") {
                library.presentLimitedLibraryPicker()
            }
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(PPTheme.iceSilver.opacity(0.14), in: Capsule())
            .foregroundColor(PPTheme.iceSilver)
        }
        .padding(14)
        .frostedGlassCard(cornerRadius: 18, rimOpacity: 0.18)
    }

    // MARK: - 顶部清冷雾面玻璃总览卡

    private var heroStatsCard: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("已释放存储空间")
                        .font(.caption)
                        .foregroundColor(PPTheme.textSecondary)
                    Text(ByteFormatterUtil.format(bytes: ledger.stats.totalFreedBytes))
                        .font(.system(size: 36, weight: .semibold))
                        .monospacedDigit()
                        .foregroundColor(PPTheme.textPrimary)
                }

                Spacer()

                if ledger.stagedTrash.count > 0 {
                    Button {
                        selectedTab = .trashVault
                    } label: {
                        VStack(alignment: .trailing, spacing: 3) {
                            Text("暂存待清理")
                                .font(.caption2)
                                .foregroundColor(PPTheme.textSecondary)
                            Text("\(ledger.stagedTrash.count) 张 · \(ByteFormatterUtil.format(bytes: ledger.stagedTotalBytes))")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundColor(PPTheme.trashRose)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(PPTheme.trashRose.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(PPTheme.trashRose.opacity(0.24), lineWidth: 0.6)
                        )
                    }
                }
            }

            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 0.6)

            HStack {
                StatMetricItem(title: "待审阅", value: "\(unreviewedTotalCount)")
                Spacer()
                StatMetricItem(title: "已审阅", value: "\(ledger.stats.totalReviewedCount)")
                Spacer()
                StatMetricItem(title: "冰盒冷却", value: "\(ledger.icebox.count)")
                Spacer()
                StatMetricItem(title: "完成冲刺", value: "\(ledger.stats.completedSprintsCount)")
            }
        }
        .padding(22)
        .frostedGlassCard(cornerRadius: 24, rimOpacity: 0.26)
    }

    // MARK: - 分类筛选入口（干净清晰、一眼明了）

    private var lensSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("分类逐张审阅")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(PPTheme.textPrimary)
                Spacer()
                Text("仅按类型筛选 · 绝不自动删")
                    .font(.caption2)
                    .foregroundColor(PPTheme.textMuted)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(FilterLens.allCases) { lens in
                    let count = countForLens(lens)
                    Button {
                        presentedScope = .lens(lens)
                    } label: {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Image(systemName: lens.iconName)
                                    .font(.system(size: 17, weight: .medium))
                                    .foregroundColor(lens.accentColor)
                                Spacer()
                                Text("\(count)")
                                    .font(.caption.monospacedDigit().weight(.medium))
                                    .foregroundColor(PPTheme.textSecondary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 3)
                                    .background(Color.white.opacity(0.06), in: Capsule())
                            }

                            VStack(alignment: .leading, spacing: 3) {
                                Text(lens.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(PPTheme.textPrimary)
                                Text(lens.subtitle)
                                    .font(.caption2)
                                    .foregroundColor(PPTheme.textSecondary)
                                    .lineLimit(1)
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frostedGlassCard(cornerRadius: 20, rimOpacity: 0.18)
                    }
                    .disabled(count == 0)
                    .opacity(count == 0 ? 0.42 : 1.0)
                }
            }
        }
    }

    // MARK: - 同刻连拍双图对比直达

    private var momentArenaSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("同刻连拍比选")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(PPTheme.textPrimary)
                Spacer()
                Text("\(pendingMomentClusters.count) 组待选")
                    .font(.caption)
                    .foregroundColor(PPTheme.textSecondary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(pendingMomentClusters.prefix(20)) { cluster in
                        Button {
                            selectedArenaCluster = cluster
                        } label: {
                            HStack(spacing: 12) {
                                AsyncThumbnailSquare(assetID: cluster.assets[0].id, library: library, size: 52)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(cluster.titleText)
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(PPTheme.textPrimary)
                                    Text("双图同步放大选最优")
                                        .font(.caption2)
                                        .foregroundColor(PPTheme.frostBlue)
                                }
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundColor(PPTheme.textMuted)
                            }
                            .padding(11)
                            .frostedGlassCard(cornerRadius: 18, rimOpacity: 0.18)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 按月整理进度

    private var monthSlicesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("按月浏览整理")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(PPTheme.textPrimary)

            if library.monthSlices.isEmpty {
                Text(library.isIndexing ? "正在读取本地相册目录…" : "暂无可整理照片")
                    .font(.subheadline)
                    .foregroundColor(PPTheme.textSecondary)
                    .padding(.vertical, 24)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(library.monthSlices) { slice in
                        let unreviewed = slice.assetIDs.reduce(0) { $0 + (ledger.isUnreviewed($1) ? 1 : 0) }
                        let reviewed = slice.totalCount - unreviewed
                        let progress = slice.totalCount > 0 ? Double(reviewed) / Double(slice.totalCount) : 1.0

                        Button {
                            if unreviewed > 0 {
                                presentedScope = .month(slice)
                            }
                        } label: {
                            HStack(spacing: 14) {
                                if let coverID = slice.assetIDs.first {
                                    AsyncThumbnailSquare(assetID: coverID, library: library, size: 50)
                                }

                                VStack(alignment: .leading, spacing: 7) {
                                    HStack {
                                        Text(slice.displayTitle)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundColor(PPTheme.textPrimary)
                                        Spacer()
                                        if unreviewed == 0 {
                                            Text("已整理完毕 ✓")
                                                .font(.caption.weight(.medium))
                                                .foregroundColor(PPTheme.keepMint)
                                        } else {
                                            Text("剩 \(unreviewed) / \(slice.totalCount)")
                                                .font(.caption.monospacedDigit())
                                                .foregroundColor(PPTheme.textSecondary)
                                        }
                                    }

                                    ProgressView(value: progress)
                                        .tint(unreviewed == 0 ? PPTheme.keepMint : PPTheme.frostBlue)
                                }
                            }
                            .padding(13)
                            .frostedGlassCard(cornerRadius: 18, rimOpacity: 0.16)
                        }
                        .disabled(unreviewed == 0)
                    }
                }
            }
        }
    }

    private func countForLens(_ lens: FilterLens) -> Int {
        let unreviewed = library.allStubs.filter { ledger.isUnreviewed($0.id) }
        switch lens {
        case .allUnreviewed:
            return unreviewed.count
        case .screenshotsOnly:
            return unreviewed.filter { $0.mediaKind == .screenshot }.count
        case .videosAndHighMP:
            return unreviewed.filter { $0.isHighPixelOrVideo }.count
        case .livePhotosOnly:
            return unreviewed.filter { $0.mediaKind == .livePhoto }.count
        case .randomSprint30:
            return min(30, unreviewed.count)
        }
    }
}

private struct StatMetricItem: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2)
                .foregroundColor(PPTheme.textMuted)
            Text(value)
                .font(.subheadline.monospacedDigit().weight(.semibold))
                .foregroundColor(PPTheme.textPrimary)
        }
    }
}

/// 异步缩略图组件（清冷细描边圆角）
struct AsyncThumbnailSquare: View {
    let assetID: String
    @ObservedObject var library: PhotoLibraryService
    var size: CGFloat = 56

    @State private var image: UIImage?
    @State private var reqID: PHImageRequestID?

    var body: some View {
        ZStack {
            Color.white.opacity(0.05)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.6)
        )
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
