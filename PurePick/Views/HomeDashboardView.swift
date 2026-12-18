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
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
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
                .padding(.vertical, 14)
            }
            .background(Color(red: 0.04, green: 0.05, blue: 0.08).ignoresSafeArea())
            .navigationTitle("留帧 PurePick")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    if library.isIndexing {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Button {
                            Task { await library.reloadLibraryIndex() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .foregroundColor(.white.opacity(0.8))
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
                .font(.title3)
                .foregroundColor(.yellow)
            VStack(alignment: .leading, spacing: 2) {
                Text("当前为“部分照片访问”模式")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.white)
                Text("点击右侧可随时向留帧授权更多待整理照片")
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.7))
            }
            Spacer()
            Button("扩展照片") {
                library.presentLimitedLibraryPicker()
            }
            .font(.caption.weight(.bold))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.yellow.opacity(0.22), in: Capsule())
            .foregroundColor(.yellow)
        }
        .padding(14)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - 顶部战果总览卡

    private var heroStatsCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("累计已释放空间")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.68))
                    Text(ByteFormatterUtil.format(bytes: ledger.stats.totalFreedBytes))
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .foregroundColor(Color(red: 0.18, green: 0.90, blue: 0.62))
                }
                Spacer()
                if ledger.stagedTrash.count > 0 {
                    Button {
                        selectedTab = .trashVault
                    } label: {
                        VStack(alignment: .trailing, spacing: 4) {
                            Text("暂存箱待释放")
                                .font(.caption2)
                                .foregroundColor(.white.opacity(0.75))
                            Text("\(ledger.stagedTrash.count) 张 · \(ByteFormatterUtil.format(bytes: ledger.stagedTotalBytes))")
                                .font(.caption.weight(.bold))
                                .foregroundColor(Color(red: 1.0, green: 0.42, blue: 0.48))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color(red: 1.0, green: 0.35, blue: 0.44).opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }

            Divider().background(Color.white.opacity(0.12))

            HStack {
                StatMetricItem(title: "待审阅", value: "\(unreviewedTotalCount)")
                Spacer()
                StatMetricItem(title: "已亲手审阅", value: "\(ledger.stats.totalReviewedCount)")
                Spacer()
                StatMetricItem(title: "犹豫冰盒", value: "\(ledger.icebox.count)")
                Spacer()
                StatMetricItem(title: "30帧冲刺", value: "\(ledger.stats.completedSprintsCount) 次")
            }
        }
        .padding(20)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.10, green: 0.13, blue: 0.20),
                    Color(red: 0.08, green: 0.10, blue: 0.15)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - 自主精筛透镜

    private var lensSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("自主精筛透镜（仅过滤流 · 零自动删）")
                .font(.headline)
                .foregroundColor(.white)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(FilterLens.allCases) { lens in
                    let count = countForLens(lens)
                    Button {
                        presentedScope = .lens(lens)
                    } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Image(systemName: lens.iconName)
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundColor(lens.accentColor)
                                Spacer()
                                Text("\(count) 张")
                                    .font(.caption.weight(.bold))
                                    .foregroundColor(.white.opacity(0.85))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.white.opacity(0.08), in: Capsule())
                            }
                            Text(lens.title)
                                .font(.subheadline.weight(.bold))
                                .foregroundColor(.white)
                            Text(lens.subtitle)
                                .font(.caption2)
                                .foregroundColor(.white.opacity(0.62))
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(red: 0.09, green: 0.11, blue: 0.16), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(lens.accentColor.opacity(0.22), lineWidth: 1)
                        )
                    }
                    .disabled(count == 0)
                    .opacity(count == 0 ? 0.45 : 1.0)
                }
            }
        }
    }

    // MARK: - 同刻连拍守擂直达

    private var momentArenaSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("同刻连拍擂台直达", systemImage: "crown.fill")
                    .font(.headline)
                    .foregroundColor(Color(red: 1.0, green: 0.82, blue: 0.40))
                Spacer()
                Text("共 \(pendingMomentClusters.count) 组连拍簇")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.65))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(pendingMomentClusters.prefix(20)) { cluster in
                        Button {
                            selectedArenaCluster = cluster
                        } label: {
                            HStack(spacing: 12) {
                                AsyncThumbnailSquare(assetID: cluster.assets[0].id, library: library, size: 54)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(cluster.titleText)
                                        .font(.caption.weight(.bold))
                                        .foregroundColor(.white)
                                    Text("双图同步缩放 PK 留优")
                                        .font(.caption2)
                                        .foregroundColor(Color(red: 1.0, green: 0.82, blue: 0.40))
                                }
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundColor(.white.opacity(0.45))
                            }
                            .padding(10)
                            .background(Color(red: 0.11, green: 0.13, blue: 0.19), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }
                }
            }
        }
    }

    // MARK: - 年月时光切片

    private var monthSlicesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("年月时光切片")
                .font(.headline)
                .foregroundColor(.white)

            if library.monthSlices.isEmpty {
                Text(library.isIndexing ? "正在建立本地轻量索引…" : "相册暂无可审阅照片")
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.6))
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
                                    AsyncThumbnailSquare(assetID: coverID, library: library, size: 52)
                                }

                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(slice.displayTitle)
                                            .font(.subheadline.weight(.bold))
                                            .foregroundColor(.white)
                                        Spacer()
                                        if unreviewed == 0 {
                                            Label("已净空", systemImage: "checkmark.seal.fill")
                                                .font(.caption.weight(.bold))
                                                .foregroundColor(Color(red: 0.18, green: 0.90, blue: 0.62))
                                        } else {
                                            Text("待审 \(unreviewed) / 共 \(slice.totalCount)")
                                                .font(.caption)
                                                .foregroundColor(.white.opacity(0.72))
                                        }
                                    }

                                    ProgressView(value: progress)
                                        .tint(Color(red: 0.18, green: 0.90, blue: 0.62))
                                }
                            }
                            .padding(12)
                            .background(Color(red: 0.09, green: 0.11, blue: 0.15), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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
                .foregroundColor(.white.opacity(0.6))
            Text(value)
                .font(.subheadline.weight(.bold))
                .foregroundColor(.white)
        }
    }
}

/// 复用型异步缩略图小方格（离开屏幕自动取消请求）
struct AsyncThumbnailSquare: View {
    let assetID: String
    @ObservedObject var library: PhotoLibraryService
    var size: CGFloat = 56

    @State private var image: UIImage?
    @State private var reqID: PHImageRequestID?

    var body: some View {
        ZStack {
            Color.white.opacity(0.06)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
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
