import SwiftUI
import Photos

/// 10 款 3A 级照片互动游戏统一沉浸舞台（集成 120Hz Canvas 粒子特效层、程序化合成音效开关、随时撤回与液态玻璃顶栏）
struct MiniGamePlayStageView: View {
    let game: MiniGameKind
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var ledger: DecisionLedgerStore

    @Environment(\.dismiss) private var dismiss
    @StateObject private var vfx = ArcadeVFXController()
    @ObservedObject private var audioEngine = ArcadeAudioHapticEngine.shared

    @State private var pool: [AssetStub] = []
    @State private var currentIndex: Int = 0
    @State private var currentBytes: Int64 = 1_500_000
    @State private var sessionDecisionsCount: Int = 0
    @State private var collectedChallengeBytes: Int64 = 0
    @State private var challengeBytesHistory: [Int64] = []

    private var currentStub: AssetStub? {
        guard currentIndex >= 0, currentIndex < pool.count else { return nil }
        return pool[currentIndex]
    }

    var body: some View {
        ZStack {
            ArcadeStageBackdrop(game: game)

            Group {
                switch game {
                case .tournament8:
                    ArcadeTournamentGameView(
                        library: library,
                        ledger: ledger,
                        vfx: vfx,
                        onDecisionsRecorded: { sessionDecisionsCount += $0 }
                    )
                case .islandSuitcase:
                    ArcadeIslandSuitcaseGameView(
                        library: library,
                        ledger: ledger,
                        vfx: vfx,
                        onDecisionsRecorded: { sessionDecisionsCount += $0 }
                    )
                case .bubblePop:
                    ArcadeBubblePopGameView(
                        library: library,
                        ledger: ledger,
                        vfx: vfx,
                        onDecisionsRecorded: { sessionDecisionsCount += $0 }
                    )
                default:
                    if let stub = currentStub {
                        singleStreamGameBody(for: stub)
                    } else {
                        completedStageView
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 16)

            // 顶层 120Hz 零命中阻挡粒子物理特效画布（空闲自动休眠零耗电）
            ArcadeParticleOverlay(vfx: vfx)
                .ignoresSafeArea()
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            GlassStatusHeaderBar {
                topArcadeHUD
            }
        }
        .onAppear {
            setupGamePool()
        }
    }

    @ViewBuilder
    private func singleStreamGameBody(for stub: AssetStub) -> some View {
        switch game {
        case .coinToss:
            ArcadeCoinTossGameView(
                stub: stub,
                estimatedBytes: currentBytes,
                library: library,
                vfx: vfx,
                onCommit: commitSinglePhotoDecision
            )
        case .luckyWheel:
            ArcadeLuckyWheelGameView(
                stub: stub,
                estimatedBytes: currentBytes,
                library: library,
                vfx: vfx,
                onCommit: commitSinglePhotoDecision
            )
        case .threeSecGut:
            ArcadeThreeSecGutGameView(
                stub: stub,
                estimatedBytes: currentBytes,
                library: library,
                vfx: vfx,
                onCommit: commitSinglePhotoDecision
            )
        case .scratchBlindBox:
            ArcadeScratchCardGameView(
                stub: stub,
                estimatedBytes: currentBytes,
                library: library,
                vfx: vfx,
                onCommit: commitSinglePhotoDecision
            )
        case .flashMemory:
            ArcadeFlashMemoryGameView(
                stub: stub,
                estimatedBytes: currentBytes,
                library: library,
                vfx: vfx,
                onCommit: commitSinglePhotoDecision
            )
        case .tugOfWar:
            ArcadeTugOfWarGameView(
                stub: stub,
                estimatedBytes: currentBytes,
                library: library,
                vfx: vfx,
                onCommit: commitSinglePhotoDecision
            )
        case .spaceTarget50MB:
            ArcadeSpaceReactorGameView(
                stub: stub,
                estimatedBytes: currentBytes,
                collectedBytes: collectedChallengeBytes,
                library: library,
                vfx: vfx,
                onCommit: commitSinglePhotoDecision
            )
        default:
            EmptyView()
        }
    }

    // MARK: - 顶部液态玻璃街机 HUD 状态栏

    private var topArcadeHUD: some View {
        HStack(spacing: 10) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(PPTheme.textPrimary)
                    .frame(width: 38, height: 38)
                    .background(Color.primary.opacity(0.08), in: Circle())
            }
            .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 19))
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityIdentifier("minigame_close_btn")
            .accessibilityLabel("退出当前游戏")

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: game.iconName)
                        .foregroundColor(game.tintColor)
                        .font(.subheadline.weight(.bold))
                    Text(game.title)
                        .font(.headline.weight(.black))
                        .foregroundColor(PPTheme.textPrimary)
                        .lineLimit(1)
                }
                Text("本局已决断 \(sessionDecisionsCount) 张 · 淘汰仅入待删清单")
                    .font(.caption2.weight(.medium))
                    .foregroundColor(PPTheme.textSecondary)
                    .lineLimit(1)
                    .numericRollTransition()
            }

            Spacer(minLength: 4)

            // 实时合成音效开关
            Button {
                audioEngine.isSoundEnabled.toggle()
                if audioEngine.isSoundEnabled {
                    audioEngine.play(.keepChime, volume: 0.65)
                }
                HapticEngine.shared.thresholdTick()
            } label: {
                Image(systemName: audioEngine.isSoundEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(audioEngine.isSoundEnabled ? game.tintColor : PPTheme.textMuted)
                    .frame(width: 36, height: 36)
                    .background(
                        audioEngine.isSoundEnabled
                            ? game.tintColor.opacity(0.14)
                            : Color.primary.opacity(0.06),
                        in: Circle()
                    )
            }
            .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 18))
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityIdentifier("arcade_sound_toggle_btn")
            .accessibilityLabel(audioEngine.isSoundEnabled ? "关闭游戏音效" : "开启游戏音效")

            // 撤回上一步
            Button {
                undoLastDecision()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(ledger.undoStack.isEmpty ? PPTheme.textMuted : PPTheme.accentBlue)
                    .frame(width: 36, height: 36)
                    .background(Color.primary.opacity(0.06), in: Circle())
            }
            .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 18))
            .frame(minWidth: 44, minHeight: 44)
            .disabled(ledger.undoStack.isEmpty)
            .accessibilityLabel("撤回上一步操作")
        }
    }

    // MARK: - 资产流管理与原子提交

    private func setupGamePool() {
        var candidates = library.allStubs.filter { ledger.isUnreviewed($0.id) }
        if game == .spaceTarget50MB {
            candidates.sort { lhs, rhs in
                if lhs.isHighPixelOrVideo != rhs.isHighPixelOrVideo {
                    return lhs.isHighPixelOrVideo
                }
                return (lhs.pixelWidth * lhs.pixelHeight) > (rhs.pixelWidth * rhs.pixelHeight)
            }
        } else {
            candidates.shuffle()
        }
        pool = candidates
        currentIndex = 0
        refreshCurrentBytesAsync()
    }

    private func refreshCurrentBytesAsync() {
        guard let stub = currentStub else {
            currentBytes = 1_500_000
            return
        }
        // 先给零延迟像素估算值，再后台精确查询，杜绝主线程卡顿
        currentBytes = PhotoLibraryService.fastEstimatedBytes(for: [stub])
        let targetID = stub.id
        Task {
            let map = await library.computeExactBytesByID(for: [targetID])
            if let exact = map[targetID], exact > 0, currentStub?.id == targetID {
                currentBytes = exact
            }
        }
    }

    private func commitSinglePhotoDecision(keep: Bool, pending: Bool, alsoFavorite: Bool) {
        guard let stub = currentStub else { return }
        let bytes = currentBytes

        var addedToReactor: Int64 = 0
        if pending {
            ledger.freezeInIcebox(stub.id, cooldownHours: 24, recordUndo: true)
        } else if keep {
            ledger.markKept(stub.id, recordUndo: true)
            if alsoFavorite && !stub.isFavorite {
                Task { _ = await library.toggleFavorite(for: stub.id) }
            }
        } else {
            ledger.stageForTrash(
                stub.id,
                estimatedBytes: bytes,
                sourceTag: "趣味游戏：\(game.title)",
                recordUndo: true
            )
            if game == .spaceTarget50MB {
                addedToReactor = bytes
                withAnimation(PPTheme.springSmooth) {
                    collectedChallengeBytes += bytes
                }
            }
        }
        challengeBytesHistory.append(addedToReactor)

        withAnimation(PPTheme.springSmooth) {
            sessionDecisionsCount += 1
            currentIndex += 1
        }
        refreshCurrentBytesAsync()
    }

    private func undoLastDecision() {
        guard let undoneID = ledger.undoLastDecision() else { return }
        HapticEngine.shared.undoTriggered()
        if sessionDecisionsCount > 0 {
            sessionDecisionsCount -= 1
        }
        if let lastBytes = challengeBytesHistory.popLast(), lastBytes > 0 {
            withAnimation(PPTheme.springSmooth) {
                collectedChallengeBytes = max(0, collectedChallengeBytes - lastBytes)
            }
        }
        if let idx = pool.firstIndex(where: { $0.id == undoneID }) {
            withAnimation(PPTheme.springSmooth) {
                currentIndex = idx
            }
            refreshCurrentBytesAsync()
        }
    }

    private var completedStageView: some View {
        VStack(spacing: 18) {
            Spacer()
            ZStack {
                Circle()
                    .fill(game.heroGradient)
                    .frame(width: 84, height: 84)
                    .shadow(color: game.tintColor.opacity(0.38), radius: 16, y: 6)
                Image(systemName: "trophy.fill")
                    .font(.largeTitle)
                    .foregroundColor(.white)
            }

            Text("全相册未整理照片已圆满通关！")
                .font(.title3.weight(.black))
                .foregroundColor(PPTheme.textPrimary)

            Text("本局共决断 \(sessionDecisionsCount) 张照片；所有淘汰照片均安全存放在“待删清单”中供您最后把关。")
                .font(.subheadline)
                .foregroundColor(PPTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)

            Button {
                dismiss()
            } label: {
                Text("返回趣味游戏大厅")
                    .font(.body.weight(.bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 30)
                    .frame(minHeight: 50)
            }
            .buttonStyle(
                ArcadeTactile3DButtonStyle(
                    baseColor: game.tintColor,
                    secondaryColor: game.secondaryTintColor,
                    cornerRadius: 25
                )
            )
            Spacer()
        }
    }
}
