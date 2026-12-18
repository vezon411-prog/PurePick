import SwiftUI

/// App Store Arcade 风格“趣味玩”小游戏中心：提供 10 种轻松好玩的照片去留决策小游戏
struct MiniGamesHubView: View {
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var ledger: DecisionLedgerStore

    @State private var activeGame: MiniGameKind?

    private var unreviewedCount: Int {
        library.allStubs.reduce(0) { $0 + (ledger.isUnreviewed($1.id) ? 1 : 0) }
    }

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                NordicCanvasBackground()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        headerIntroCard

                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(MiniGameKind.allCases) { game in
                                Button {
                                    HapticEngine.shared.thresholdTick()
                                    activeGame = game
                                } label: {
                                    MiniGameGridCard(game: game)
                                }
                                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 20))
                                .disabled(unreviewedCount == 0)
                                .opacity(unreviewedCount == 0 ? 0.5 : 1.0)
                                .accessibilityIdentifier("minigame_card_\(game.rawValue)")
                                .accessibilityLabel("小游戏 \(game.badgeNumber)：\(game.title)，\(game.subtitle)")
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
            }
            .navigationTitle("趣味挑图")
            .navigationBarTitleDisplayMode(.large)
            .fullScreenCover(item: $activeGame) { game in
                MiniGamePlayStageView(
                    game: game,
                    library: library,
                    ledger: ledger
                )
            }
        }
    }

    private var headerIntroCard: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [PPTheme.accentBlue, Color(uiColor: .systemIndigo)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 54, height: 54)
                Image(systemName: "gamecontroller.fill")
                    .font(.title2)
                    .foregroundColor(.white)
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text("10 种趣味小游戏助你做决定")
                        .font(.headline)
                        .foregroundColor(PPTheme.textPrimary)
                }
                Text(unreviewedCount > 0
                     ? "当前还有 \(unreviewedCount) 张未整理 · 所有淘汰照片都会先放进“待删清单”，放心玩不怕误删"
                     : "太棒了！当前所有照片都已经整理完啦")
                    .font(.caption)
                    .foregroundColor(PPTheme.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frostedGlassCard(cornerRadius: 20)
    }
}

private struct MiniGameGridCard: View {
    let game: MiniGameKind

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(game.tintColor.opacity(0.15))
                        .frame(width: 40, height: 40)
                    Image(systemName: game.iconName)
                        .font(.body.weight(.bold))
                        .foregroundColor(game.tintColor)
                }

                Spacer()

                Text(game.tagText)
                    .font(.caption2.weight(.bold))
                    .foregroundColor(game.tintColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(game.tintColor.opacity(0.12), in: Capsule())
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(game.title)
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(PPTheme.textPrimary)
                    .lineLimit(1)

                Text(game.subtitle)
                    .font(.caption2)
                    .foregroundColor(PPTheme.textSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
        .frostedGlassCard(cornerRadius: 20)
    }
}
