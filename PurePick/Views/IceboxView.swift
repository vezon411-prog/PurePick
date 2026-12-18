import SwiftUI

/// 24h 犹豫冰盒：容纳当时拿不定主意的照片，情绪冷却后一键复审
struct IceboxView: View {
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var ledger: DecisionLedgerStore

    @State private var reviewScope: SessionScope?

    private let gridColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                Color(red: 0.04, green: 0.05, blue: 0.08).ignoresSafeArea()

                if ledger.icebox.isEmpty {
                    emptyIceboxView
                } else {
                    let now = Date()
                    let unlocked = ledger.unlockedIceboxEntries(at: now)
                    let allEntries = ledger.iceboxSorted

                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            iceboxHeaderCard(unlockedCount: unlocked.count, totalCount: allEntries.count)

                            LazyVGrid(columns: gridColumns, spacing: 10) {
                                ForEach(allEntries) { entry in
                                    IceboxGridCell(
                                        entry: entry,
                                        now: now,
                                        library: library,
                                        onReviewSingle: {
                                            // 不预先移除冰盒记录：待用户在复审卡片上真正滑选后再变更状态，中途退出不丢记录
                                            reviewScope = .iceboxReview([entry.assetID])
                                        }
                                    )
                                }
                            }
                        }
                        .padding(16)
                    }
                }
            }
            .navigationTitle("24h 犹豫冰盒")
            .fullScreenCover(item: $reviewScope) { scope in
                NavigationStack {
                    SwipeDeckContainerView(
                        scope: scope,
                        library: library,
                        ledger: ledger,
                        isEmbeddedInTab: false,
                        onJumpToTrash: { reviewScope = nil }
                    )
                }
            }
        }
    }

    private func iceboxHeaderCard(unlockedCount: Int, totalCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "snowflake")
                    .font(.title3)
                    .foregroundColor(Color(red: 0.35, green: 0.78, blue: 0.98))
                Text("已冷却可复审 \(unlockedCount) 张 / 冰封总计 \(totalCount) 张")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(.white)
            }

            Text("刷相册遇到犹豫不决的照片下滑即可冰封于此。冷却 24 小时跳出当时情境后，去留往往一眼即明。")
                .font(.caption)
                .foregroundColor(.white.opacity(0.68))

            HStack(spacing: 10) {
                if unlockedCount > 0 {
                    Button {
                        let ids = ledger.unlockedIceboxEntries().map(\.assetID)
                        reviewScope = .iceboxReview(ids)
                    } label: {
                        Text("复审已冷却照片 (\(unlockedCount))")
                            .font(.caption.weight(.bold))
                            .foregroundColor(.black)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(Color(red: 0.35, green: 0.78, blue: 0.98), in: Capsule())
                    }
                }

                Button {
                    let allIDs = ledger.iceboxSorted.map(\.assetID)
                    reviewScope = .iceboxReview(allIDs)
                } label: {
                    Text("全部提前解冻复审")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white.opacity(0.85))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Color.white.opacity(0.1), in: Capsule())
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(red: 0.08, green: 0.11, blue: 0.17), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var emptyIceboxView: some View {
        VStack(spacing: 14) {
            Image(systemName: "snowflake.circle")
                .font(.system(size: 50))
                .foregroundColor(Color(red: 0.35, green: 0.78, blue: 0.98).opacity(0.45))
            Text("犹豫冰盒暂无照片")
                .font(.headline)
                .foregroundColor(.white)
            Text("在“逐帧刷”主界面遇到纠结照片时向下滑动，即可将其冰封 24 小时，保持清理心流不中断。")
                .font(.caption)
                .foregroundColor(.white.opacity(0.62))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
    }
}

private struct IceboxGridCell: View {
    let entry: IceboxEntry
    let now: Date
    @ObservedObject var library: PhotoLibraryService
    let onReviewSingle: () -> Void

    var body: some View {
        let unlocked = entry.isUnlocked(at: now)
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                AsyncThumbnailSquare(assetID: entry.assetID, library: library, size: geo.size.width)

                Text(entry.remainingText(at: now))
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(unlocked ? .black : .white)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .background(
                        unlocked
                            ? Color(red: 0.35, green: 0.78, blue: 0.98)
                            : Color.black.opacity(0.72)
                    )
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .onTapGesture {
                onReviewSingle()
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}
