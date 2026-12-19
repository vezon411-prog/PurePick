import SwiftUI

/// Apple Arcade 主机卡带风格“趣味挑图”游戏大厅：10 款声、光、触、物理全拟真互动决策游戏
struct MiniGamesHubView: View {
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var ledger: DecisionLedgerStore
    @ObservedObject private var audioEngine = ArcadeAudioHapticEngine.shared

    @State private var activeGame: MiniGameKind?

    private var unreviewedCount: Int {
        max(0, library.allStubs.count - ledger.keptIDs.count - ledger.stagedTrash.count - ledger.icebox.count)
    }

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                NordicCanvasBackground()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        arcadeHeroShowcaseBanner

                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(MiniGameKind.allCases) { game in
                                Button {
                                    ArcadeAudioHapticEngine.shared.play(.keepChime, volume: 0.55)
                                    HapticEngine.shared.thresholdTick()
                                    activeGame = game
                                } label: {
                                    MiniGameArcadeCartridgeCard(game: game)
                                }
                                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 22))
                                .disabled(unreviewedCount == 0)
                                .opacity(unreviewedCount == 0 ? 0.48 : 1.0)
                                .accessibilityIdentifier("minigame_card_\(game.rawValue)")
                                .accessibilityLabel("第 \(game.badgeNumber) 款游戏：\(game.title)，\(game.subtitle)")
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 30)
                }
            }
            .navigationTitle("趣味挑图")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        audioEngine.isSoundEnabled.toggle()
                        if audioEngine.isSoundEnabled {
                            audioEngine.play(.wheelJackpot, volume: 0.65)
                        }
                        HapticEngine.shared.thresholdTick()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: audioEngine.isSoundEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                                .font(.caption.weight(.bold))
                            Text(audioEngine.isSoundEnabled ? "音效开" : "已静音")
                                .font(.caption.weight(.bold))
                        }
                        .foregroundColor(audioEngine.isSoundEnabled ? PPTheme.accentBlue : PPTheme.textSecondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(
                            audioEngine.isSoundEnabled
                                ? PPTheme.accentBlue.opacity(0.12)
                                : Color.primary.opacity(0.06),
                            in: Capsule()
                        )
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityLabel(audioEngine.isSoundEnabled ? "游戏音效已开启，点击静音" : "游戏已静音，点击开启音效")
                }
            }
            .fullScreenCover(item: $activeGame) { game in
                MiniGamePlayStageView(
                    game: game,
                    library: library,
                    ledger: ledger
                )
            }
        }
    }

    // MARK: - 顶部 Apple Arcade 旗舰陈列舱横幅

    private var arcadeHeroShowcaseBanner: some View {
        ZStack(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.10, green: 0.16, blue: 0.34),
                            Color(red: 0.20, green: 0.14, blue: 0.44),
                            Color(red: 0.08, green: 0.32, blue: 0.54)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.42), Color.white.opacity(0.08)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.2
                        )
                )
                .shadow(color: Color(red: 0.12, green: 0.20, blue: 0.48).opacity(0.28), radius: 16, y: 8)

            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color.cyan.opacity(0.28), Color.clear],
                        center: .center,
                        startRadius: 4,
                        endRadius: 90
                    )
                )
                .frame(width: 170, height: 170)
                .offset(x: 35, y: -35)
                .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Label("ARCADE 声触物理引擎", systemImage: "gamecontroller.fill")
                        .font(.caption2.weight(.black))
                        .foregroundColor(.black)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color(red: 1.0, green: 0.84, blue: 0.28), in: Capsule())

                    Spacer()

                    if unreviewedCount > 0 {
                        Button {
                            ArcadeAudioHapticEngine.shared.play(.wheelJackpot, volume: 0.72)
                            activeGame = MiniGameKind.allCases.randomElement()
                        } label: {
                            Label("随机开一局", systemImage: "dice.fill")
                                .font(.caption.weight(.heavy))
                                .foregroundColor(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.white.opacity(0.18), in: Capsule())
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.8))
                        }
                        .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 16))
                    }
                }

                Text("10 款高质感小游戏 · 治好删图纠结")
                    .font(.title3.weight(.black))
                    .foregroundColor(.white)

                Text(
                    unreviewedCount > 0
                        ? "配备实时合成音效、CoreHaptics 触觉棘轮与 120Hz 粒子特效 · 剩余 \(unreviewedCount) 张待挑选（淘汰照片仅入“待删清单”兜底）"
                        : "太棒了！相册内所有照片均已整理完毕"
                )
                .font(.caption)
                .foregroundColor(.white.opacity(0.84))
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(18)
        }
    }
}

/// 立体主机游戏卡带式卡片（顶部渐变光影橱窗 + 浮雕徽章 + 底部磨砂信息仓）
private struct MiniGameArcadeCartridgeCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let game: MiniGameKind

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 顶部高光渐变光影艺术头图区
            ZStack(alignment: .topLeading) {
                game.heroGradient

                // 右下角大尺寸半透明水印图腾
                Image(systemName: game.iconName)
                    .font(.largeTitle.weight(.black))
                    .foregroundColor(.white.opacity(0.18))
                    .scaleEffect(1.45)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.trailing, 14)
                    .padding(.bottom, 8)

                HStack {
                    // 立体玻璃前景主徽标
                    ZStack {
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(Color.white.opacity(0.24))
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.55), lineWidth: 1.0)
                            )
                            .frame(width: 42, height: 42)
                        Image(systemName: game.iconName)
                            .font(.headline.weight(.black))
                            .foregroundColor(.white)
                            .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
                    }

                    Spacer()

                    Text(String(format: "#%02d", game.badgeNumber))
                        .font(.caption2.monospacedDigit().weight(.black))
                        .foregroundColor(.white.opacity(0.92))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.24), in: Capsule())
                }
                .padding(12)
            }
            .frame(height: 74)

            // 底部纯净卡片说明仓
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(game.title)
                        .font(.subheadline.weight(.heavy))
                        .foregroundColor(PPTheme.textPrimary)
                        .lineLimit(1)

                    Spacer(minLength: 2)
                }

                Text(game.subtitle)
                    .font(.caption2)
                    .foregroundColor(PPTheme.textSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 2)

                HStack {
                    Text(game.tagText)
                        .font(.caption2.weight(.bold))
                        .foregroundColor(game.tintColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(game.tintColor.opacity(0.13), in: Capsule())

                    Spacer()

                    HStack(spacing: 3) {
                        Text("开玩")
                            .font(.caption2.weight(.heavy))
                        Image(systemName: "play.fill")
                            .font(.caption2)
                    }
                    .foregroundColor(game.tintColor)
                }
            }
            .padding(13)
            .frame(maxWidth: .infinity, minHeight: 108, alignment: .topLeading)
            .background(PPTheme.cardSurface)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(colorScheme == .dark ? 0.22 : 0.90),
                            game.tintColor.opacity(0.25)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0
                )
        )
        .shadow(
            color: game.tintColor.opacity(colorScheme == .dark ? 0.22 : 0.12),
            radius: 12,
            y: 5
        )
    }
}
