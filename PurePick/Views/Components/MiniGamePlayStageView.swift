import SwiftUI
import Photos

/// 10 种趣味挑图小游戏统一互动舞台（带沉浸式液态玻璃状态栏、随时撤回与丝滑物理弹簧动效）
struct MiniGamePlayStageView: View {
    let game: MiniGameKind
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var ledger: DecisionLedgerStore

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // 通用单张流池
    @State private var pool: [AssetStub] = []
    @State private var currentIndex: Int = 0
    @State private var currentBytes: Int64 = 0

    // ① 抛硬币状态
    @State private var coinRotation: Double = 0
    @State private var isCoinFlipping: Bool = false
    @State private var coinResultKeep: Bool? = nil

    // ② 大转盘状态
    @State private var wheelAngle: Double = 0
    @State private var isWheelSpinning: Bool = false
    @State private var wheelOutcomeIndex: Int? = nil
    private let wheelLabels = ["保留这张", "放入待删", "先放待定", "保留并收藏", "放入待删", "保留这张"]

    // ③ 3秒直觉状态
    @State private var gutTimeLeft: Double = 3.0
    @State private var gutStreak: Int = 0
    @State private var gutTimeoutBanner: String? = nil
    @State private var timerTask: Task<Void, Never>? = nil

    // ④ 八强淘汰赛状态
    @State private var bracketRoundPool: [AssetStub] = []
    @State private var bracketWinners: [AssetStub] = []
    @State private var bracketPairIndex: Int = 0
    @State private var bracketChampion: AssetStub? = nil

    // ⑤ 盲盒刮刮卡状态
    @State private var scratchedTiles: Set<Int> = []

    // ⑥ 孤岛行李箱 & ⑦ 解压戳泡泡 6张组状态
    @State private var batchSix: [AssetStub] = []
    @State private var selectedBatchIDs: Set<String> = []

    // ⑧ 1秒闪现状态
    @State private var isFlashHidden: Bool = false
    @State private var flashTask: Task<Void, Never>? = nil

    // ⑨ 拔河状态 (-5 ... +5)
    @State private var tugScore: Int = 0

    // ⑩ 凑够 50MB 挑战状态
    @State private var collectedChallengeBytes: Int64 = 0
    private let targetChallengeBytes: Int64 = 50 * 1024 * 1024

    private var currentStub: AssetStub? {
        guard currentIndex >= 0, currentIndex < pool.count else { return nil }
        return pool[currentIndex]
    }

    var body: some View {
        ZStack {
            NordicCanvasBackground()

            Group {
                switch game {
                case .coinToss:
                    coinTossStage
                case .luckyWheel:
                    luckyWheelStage
                case .threeSecGut:
                    threeSecGutStage
                case .tournament8:
                    tournamentStage
                case .scratchBlindBox:
                    scratchStage
                case .islandSuitcase:
                    islandSuitcaseStage
                case .bubblePop:
                    bubblePopStage
                case .flashMemory:
                    flashMemoryStage
                case .tugOfWar:
                    tugOfWarStage
                case .spaceTarget50MB:
                    spaceTargetStage
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 16)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            GlassStatusHeaderBar {
                topBar
            }
        }
        .onAppear {
            setupGameSession()
        }
        .onDisappear {
            timerTask?.cancel()
            flashTask?.cancel()
        }
    }

    // MARK: - 顶部液态玻璃状态栏

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                timerTask?.cancel()
                flashTask?.cancel()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(PPTheme.textSecondary)
                    .frame(width: 38, height: 38)
                    .background(Color.primary.opacity(0.07), in: Circle())
            }
            .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 19))
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityIdentifier("minigame_close_btn")
            .accessibilityLabel("关闭小游戏")

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: game.iconName)
                        .foregroundColor(game.tintColor)
                        .font(.subheadline)
                    Text(game.title)
                        .font(.headline.weight(.bold))
                        .foregroundColor(PPTheme.textPrimary)
                }
                Text(game.subtitle)
                    .font(.caption2)
                    .foregroundColor(PPTheme.textSecondary)
                    .lineLimit(1)
            }

            Spacer()

            Button {
                undoLastMove()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(ledger.undoStack.isEmpty ? PPTheme.textMuted : PPTheme.accentBlue)
                    .frame(width: 38, height: 38)
                    .background(Color.primary.opacity(0.06), in: Circle())
            }
            .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 19))
            .frame(minWidth: 44, minHeight: 44)
            .disabled(ledger.undoStack.isEmpty)
            .accessibilityLabel("撤回上一步")
        }
    }

    // MARK: - 初始化与通用推进

    private func setupGameSession() {
        var unreviewed = library.allStubs.filter { ledger.isUnreviewed($0.id) }
        if game == .spaceTarget50MB {
            // 优先按像素/视频大小排序，让凑 50MB 更有爽感
            unreviewed.sort { lhs, rhs in
                if lhs.isHighPixelOrVideo != rhs.isHighPixelOrVideo {
                    return lhs.isHighPixelOrVideo
                }
                return (lhs.pixelWidth * lhs.pixelHeight) > (rhs.pixelWidth * rhs.pixelHeight)
            }
        } else {
            unreviewed.shuffle()
        }

        pool = unreviewed
        currentIndex = 0
        refreshCurrentAssetBytes()

        switch game {
        case .threeSecGut:
            startThreeSecCountdown()
        case .tournament8:
            startNewTournament()
        case .scratchBlindBox:
            scratchedTiles = []
        case .islandSuitcase, .bubblePop:
            dealNextBatchOfSix()
        case .flashMemory:
            triggerFlashReveal()
        case .tugOfWar:
            tugScore = 0
        default:
            break
        }
    }

    private func refreshCurrentAssetBytes() {
        guard let stub = currentStub, let asset = library.asset(for: stub.id) else {
            currentBytes = 1_500_000
            return
        }
        currentBytes = max(120_000, AssetXRayAnalyzer.quickEstimatedBytes(for: asset))
    }

    private func commitSingleDecision(keep: Bool, pending: Bool = false, alsoFavorite: Bool = false) {
        guard let stub = currentStub else { return }
        let bytes = currentBytes

        if pending {
            HapticEngine.shared.iceboxFrozen()
            ledger.freezeInIcebox(stub.id, cooldownHours: 24, recordUndo: true)
        } else if keep {
            HapticEngine.shared.keepConfirmed()
            ledger.markKept(stub.id, recordUndo: true)
            if alsoFavorite && !stub.isFavorite {
                Task { _ = await library.toggleFavorite(for: stub.id) }
            }
        } else {
            HapticEngine.shared.trashStaged()
            ledger.stageForTrash(stub.id, estimatedBytes: bytes, sourceTag: "趣味小游戏：\(game.title)", recordUndo: true)
            if game == .spaceTarget50MB {
                withAnimation(PPTheme.springSmooth) {
                    collectedChallengeBytes += bytes
                }
            }
        }

        advanceToNextSinglePhoto()
    }

    private func advanceToNextSinglePhoto() {
        withAnimation(PPTheme.springSmooth) {
            currentIndex += 1
            coinResultKeep = nil
            wheelOutcomeIndex = nil
            scratchedTiles.removeAll()
            tugScore = 0
        }
        refreshCurrentAssetBytes()
        if game == .threeSecGut {
            startThreeSecCountdown()
        } else if game == .flashMemory {
            triggerFlashReveal()
        }
    }

    private func undoLastMove() {
        guard let undoneID = ledger.undoLastDecision() else { return }
        HapticEngine.shared.undoTriggered()
        if let idx = pool.firstIndex(where: { $0.id == undoneID }) {
            withAnimation(PPTheme.springSmooth) {
                currentIndex = idx
                coinResultKeep = nil
                wheelOutcomeIndex = nil
                tugScore = 0
            }
            refreshCurrentAssetBytes()
        }
    }

    // MARK: - ① 抛硬币定去留

    @ViewBuilder
    private var coinTossStage: some View {
        if let stub = currentStub {
            VStack(spacing: 16) {
                GamePhotoPreviewCard(assetID: stub.id, library: library)

                VStack(spacing: 14) {
                    Button {
                        tossCoin()
                    } label: {
                        ZStack {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: coinResultKeep == false
                                            ? [PPTheme.deleteRed, Color.orange]
                                            : [Color(red: 1.0, green: 0.78, blue: 0.22), Color(red: 0.95, green: 0.56, blue: 0.12)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 84, height: 84)
                                .shadow(color: Color.orange.opacity(0.32), radius: 12, y: 5)

                            VStack(spacing: 2) {
                                Image(systemName: coinResultKeep == nil ? "hand.tap.fill" : (coinResultKeep == true ? "checkmark" : "trash.fill"))
                                    .font(.title3.weight(.bold))
                                Text(coinResultKeep == nil ? "抛硬币" : (coinResultKeep == true ? "留" : "删"))
                                    .font(.subheadline.weight(.bold))
                            }
                            .foregroundColor(.white)
                        }
                        .rotation3DEffect(.degrees(coinRotation), axis: (x: 1, y: 0, z: 0))
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 42))
                    .disabled(isCoinFlipping)
                    .accessibilityIdentifier("coin_toss_trigger_btn")

                    if let res = coinResultKeep {
                        Text(res ? "硬币结果：建议【保留这张】！" : "硬币结果：建议【放入待删】！")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(res ? PPTheme.keepGreen : PPTheme.deleteRed)

                        HStack(spacing: 12) {
                            Button {
                                commitSingleDecision(keep: !res)
                            } label: {
                                Text(res ? "不听，我要删掉" : "不舍得，我要留下")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundColor(PPTheme.textPrimary)
                                    .frame(maxWidth: .infinity, minHeight: 46)
                                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 14))

                            Button {
                                commitSingleDecision(keep: res)
                            } label: {
                                Text("听硬币的，执行！")
                                    .font(.footnote.weight(.bold))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity, minHeight: 46)
                                    .background(PPTheme.accentBlue, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 14))
                            .accessibilityIdentifier("coin_confirm_btn")
                        }
                    } else {
                        Text("点上方金币抛起：在落下的瞬间感受你真实的心意")
                            .font(.caption)
                            .foregroundColor(PPTheme.textSecondary)
                    }
                }
                .padding(16)
                .frostedGlassCard(cornerRadius: 22)
            }
        } else {
            gameCompletedView
        }
    }

    private func tossCoin() {
        guard !isCoinFlipping else { return }
        isCoinFlipping = true
        HapticEngine.shared.thresholdTick()
        let nextKeep = Bool.random()
        withAnimation(reduceMotion ? .none : .spring(response: 0.75, dampingFraction: 0.68)) {
            coinRotation += 720
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
            HapticEngine.shared.arenaChampionCrowned()
            withAnimation(PPTheme.springSnappy) {
                coinResultKeep = nextKeep
                isCoinFlipping = false
            }
        }
    }

    // MARK: - ② 幸运大转盘

    @ViewBuilder
    private var luckyWheelStage: some View {
        if let stub = currentStub {
            VStack(spacing: 14) {
                GamePhotoPreviewCard(assetID: stub.id, library: library)

                VStack(spacing: 12) {
                    ZStack(alignment: .top) {
                        ZStack {
                            Circle()
                                .fill(
                                    AngularGradient(
                                        colors: [
                                            PPTheme.keepGreen.opacity(0.85),
                                            PPTheme.deleteRed.opacity(0.85),
                                            PPTheme.pendingIndigo.opacity(0.85),
                                            Color.pink.opacity(0.85),
                                            PPTheme.warmOrange.opacity(0.85),
                                            PPTheme.accentBlue.opacity(0.85),
                                            PPTheme.keepGreen.opacity(0.85)
                                        ],
                                        center: .center
                                    )
                                )
                                .frame(width: 124, height: 124)
                                .overlay(Circle().strokeBorder(Color.white, lineWidth: 3))
                                .rotationEffect(.degrees(wheelAngle))

                            Button {
                                spinLuckyWheel()
                            } label: {
                                Text(isWheelSpinning ? "转动中" : "抽奖")
                                    .font(.caption.weight(.bold))
                                    .foregroundColor(PPTheme.accentBlue)
                                    .frame(width: 48, height: 48)
                                    .background(Color.white, in: Circle())
                                    .shadow(color: .black.opacity(0.18), radius: 5, y: 2)
                            }
                            .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 24))
                            .disabled(isWheelSpinning)
                        }

                        Image(systemName: "arrowtriangle.down.fill")
                            .font(.body)
                            .foregroundColor(PPTheme.deleteRed)
                            .offset(y: -8)
                    }

                    if let idx = wheelOutcomeIndex {
                        let outcome = wheelLabels[idx]
                        Text("转盘抽中：【\(outcome)】")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(PPTheme.accentBlue)

                        HStack(spacing: 10) {
                            Button("改选保留") {
                                commitSingleDecision(keep: true)
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundColor(PPTheme.keepGreen)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(PPTheme.keepGreen.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                            Button("按抽中结果执行") {
                                executeWheelOutcome(idx)
                            }
                            .font(.caption.weight(.bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(PPTheme.accentBlue, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    } else {
                        Text("点击圆盘中心“抽奖”按钮转出决定")
                            .font(.caption)
                            .foregroundColor(PPTheme.textSecondary)
                    }
                }
                .padding(16)
                .frostedGlassCard(cornerRadius: 22)
            }
        } else {
            gameCompletedView
        }
    }

    private func spinLuckyWheel() {
        guard !isWheelSpinning else { return }
        isWheelSpinning = true
        wheelOutcomeIndex = nil
        HapticEngine.shared.thresholdTick()
        let chosen = Int.random(in: 0..<wheelLabels.count)
        let extraDegrees = Double.random(in: 1080...1800)
        withAnimation(reduceMotion ? .none : .timingCurve(0.14, 0.88, 0.22, 1.0, duration: 1.4)) {
            wheelAngle += extraDegrees
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 0.1 : 1.42)) {
            HapticEngine.shared.arenaChampionCrowned()
            withAnimation(PPTheme.springSnappy) {
                wheelOutcomeIndex = chosen
                isWheelSpinning = false
            }
        }
    }

    private func executeWheelOutcome(_ index: Int) {
        switch index {
        case 0, 5:
            commitSingleDecision(keep: true)
        case 1, 4:
            commitSingleDecision(keep: false)
        case 2:
            commitSingleDecision(keep: false, pending: true)
        case 3:
            commitSingleDecision(keep: true, alsoFavorite: true)
        default:
            commitSingleDecision(keep: true)
        }
    }

    // MARK: - ③ 3 秒直觉快选

    @ViewBuilder
    private var threeSecGutStage: some View {
        if let stub = currentStub {
            VStack(spacing: 14) {
                HStack {
                    Label("直觉连击 \(gutStreak)", systemImage: "flame.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(PPTheme.warmOrange)
                        .numericRollTransition()
                    Spacer()
                    Text(String(format: "剩余 %.1f 秒", max(0, gutTimeLeft)))
                        .font(.subheadline.monospacedDigit().weight(.bold))
                        .foregroundColor(gutTimeLeft < 1.1 ? PPTheme.deleteRed : PPTheme.accentBlue)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frostedGlassCard(cornerRadius: 16)

                if let tip = gutTimeoutBanner {
                    Text(tip)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(PPTheme.pendingIndigo)
                }

                GamePhotoPreviewCard(assetID: stub.id, library: library)
                    .overlay(alignment: .topTrailing) {
                        ProgressView(value: max(0, min(1, gutTimeLeft / 3.0)))
                            .progressViewStyle(.circular)
                            .tint(.white)
                            .padding(14)
                    }

                HStack(spacing: 14) {
                    Button {
                        timerTask?.cancel()
                        gutTimeoutBanner = nil
                        gutStreak += 1
                        commitSingleDecision(keep: false)
                    } label: {
                        Label("第一直觉：删", systemImage: "trash.fill")
                            .font(.body.weight(.bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .background(PPTheme.deleteRed, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 16))

                    Button {
                        timerTask?.cancel()
                        gutTimeoutBanner = nil
                        gutStreak += 1
                        commitSingleDecision(keep: true)
                    } label: {
                        Label("第一直觉：留", systemImage: "checkmark.circle.fill")
                            .font(.body.weight(.bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .background(PPTheme.keepGreen, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 16))
                }
            }
        } else {
            gameCompletedView
        }
    }

    private func startThreeSecCountdown() {
        timerTask?.cancel()
        guard currentStub != nil else { return }
        gutTimeLeft = 3.0
        timerTask = Task { @MainActor in
            while gutTimeLeft > 0.05 && !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 100_000_000)
                if Task.isCancelled { return }
                gutTimeLeft = max(0, gutTimeLeft - 0.1)
            }
            guard !Task.isCancelled, currentStub != nil else { return }
            // 超时绝不误删，自动安全放入“待定”
            gutStreak = 0
            gutTimeoutBanner = "超过 3 秒犹豫啦，上一张已安全放进“待定”稍后再看"
            commitSingleDecision(keep: false, pending: true)
        }
    }

    // MARK: - ④ 照片八强淘汰赛

    @ViewBuilder
    private var tournamentStage: some View {
        if let champ = bracketChampion {
            VStack(spacing: 18) {
                Spacer()
                Image(systemName: "trophy.fill")
                    .font(.largeTitle)
                    .foregroundColor(.orange)
                Text("本轮冠军照片诞生！")
                    .font(.title3.weight(.bold))
                    .foregroundColor(PPTheme.textPrimary)

                GamePhotoPreviewCard(assetID: champ.id, library: library)
                    .frame(maxHeight: 320)

                Text("冠军已自动保留，被淘汰的照片已放入“待删清单”供你随时核对。")
                    .font(.caption)
                    .foregroundColor(PPTheme.textSecondary)
                    .multilineTextAlignment(.center)

                Button {
                    startNewTournament()
                } label: {
                    Text("开启下一届淘汰赛")
                        .font(.body.weight(.semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(PPTheme.accentBlue, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 16))
                Spacer()
            }
        } else if bracketPairIndex + 1 < bracketRoundPool.count {
            let left = bracketRoundPool[bracketPairIndex]
            let right = bracketRoundPool[bracketPairIndex + 1]
            let stageTitle = bracketRoundPool.count >= 8 ? "八强赛" : (bracketRoundPool.count >= 4 ? "半决赛" : "总决赛")

            VStack(spacing: 10) {
                Text("\(stageTitle) · 点选你更喜欢的一张晋级")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(PPTheme.accentBlue)

                Button {
                    pickTournamentWinner(winner: left, loser: right)
                } label: {
                    ZStack(alignment: .bottom) {
                        GamePhotoPreviewCard(assetID: left.id, library: library)
                        Text("✓ 选上面这张晋级")
                            .font(.caption.weight(.bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 8)
                            .background(PPTheme.accentBlue, in: Capsule())
                            .padding(.bottom, 10)
                    }
                }
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 22))

                Button("两张都喜欢（都保留，上面晋级）") {
                    pickTournamentWinner(winner: left, loser: right, keepLoserToo: true)
                }
                .font(.caption.weight(.semibold))
                .foregroundColor(PPTheme.keepGreen)
                .padding(.vertical, 4)

                Button {
                    pickTournamentWinner(winner: right, loser: left)
                } label: {
                    ZStack(alignment: .bottom) {
                        GamePhotoPreviewCard(assetID: right.id, library: library)
                        Text("✓ 选下面这张晋级")
                            .font(.caption.weight(.bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 8)
                            .background(PPTheme.keepGreen, in: Capsule())
                            .padding(.bottom, 10)
                    }
                }
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 22))
            }
        } else {
            gameCompletedView
        }
    }

    private func startNewTournament() {
        let candidates = library.allStubs.filter { ledger.isUnreviewed($0.id) }.shuffled()
        let count = candidates.count >= 8 ? 8 : (candidates.count >= 4 ? 4 : (candidates.count >= 2 ? 2 : 0))
        guard count >= 2 else {
            bracketRoundPool = []
            bracketChampion = nil
            return
        }
        bracketRoundPool = Array(candidates.prefix(count))
        bracketWinners = []
        bracketPairIndex = 0
        bracketChampion = nil
    }

    private func pickTournamentWinner(winner: AssetStub, loser: AssetStub, keepLoserToo: Bool = false) {
        if keepLoserToo {
            HapticEngine.shared.keepConfirmed()
            ledger.markKept(loser.id, recordUndo: true)
        } else {
            HapticEngine.shared.arenaChampionCrowned()
            let bytes = library.asset(for: loser.id).map { AssetXRayAnalyzer.quickEstimatedBytes(for: $0) } ?? 1_200_000
            ledger.stageForTrash(loser.id, estimatedBytes: bytes, sourceTag: "照片八强淘汰赛", recordUndo: true)
        }

        bracketWinners.append(winner)
        if bracketPairIndex + 2 < bracketRoundPool.count {
            withAnimation(PPTheme.springSmooth) {
                bracketPairIndex += 2
            }
        } else if bracketWinners.count >= 2 {
            withAnimation(PPTheme.springSmooth) {
                bracketRoundPool = bracketWinners
                bracketWinners = []
                bracketPairIndex = 0
            }
        } else if let finalChamp = bracketWinners.first {
            HapticEngine.shared.sprintMilestoneReached()
            ledger.markKept(finalChamp.id, recordUndo: true)
            withAnimation(PPTheme.springSmooth) {
                bracketChampion = finalChamp
            }
        }
    }

    // MARK: - ⑤ 盲盒刮刮卡

    @ViewBuilder
    private var scratchStage: some View {
        if let stub = currentStub {
            VStack(spacing: 14) {
                ZStack {
                    GamePhotoPreviewCard(assetID: stub.id, library: library)

                    GeometryReader { geo in
                        let cols = [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)]
                        let cellH = max(40, (geo.size.height - 8) / 3.0)
                        LazyVGrid(columns: cols, spacing: 4) {
                            ForEach(0..<9, id: \.self) { idx in
                                let opened = scratchedTiles.contains(idx)
                                Button {
                                    if !opened {
                                        HapticEngine.shared.thresholdTick()
                                        withAnimation(PPTheme.springSnappy) {
                                            _ = scratchedTiles.insert(idx)
                                        }
                                    }
                                } label: {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(.regularMaterial)
                                        .overlay(
                                            VStack(spacing: 4) {
                                                Image(systemName: "sparkles")
                                                    .font(.callout)
                                                Text("点此刮开")
                                                    .font(.caption2.weight(.semibold))
                                            }
                                            .foregroundColor(PPTheme.textSecondary)
                                        )
                                        .frame(height: cellH)
                                }
                                .opacity(opened ? 0.0 : 0.97)
                                .allowsHitTesting(!opened)
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                }

                HStack {
                    Text("已刮开 \(scratchedTiles.count)/9 格")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(PPTheme.textSecondary)
                    Spacer()
                    Button("全部刮开看原图") {
                        HapticEngine.shared.thresholdTick()
                        withAnimation(PPTheme.springSmooth) {
                            scratchedTiles = Set(0..<9)
                        }
                    }
                    .font(.caption.weight(.bold))
                    .foregroundColor(PPTheme.accentBlue)
                }

                HStack(spacing: 12) {
                    Button {
                        commitSingleDecision(keep: false)
                    } label: {
                        Text("没啥印象 · 放待删")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(PPTheme.deleteRed, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 16))

                    Button {
                        commitSingleDecision(keep: true)
                    } label: {
                        Text("很有回忆 · 留下来")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(PPTheme.keepGreen, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 16))
                }
            }
        } else {
            gameCompletedView
        }
    }

    // MARK: - ⑥ 孤岛行李箱（6 张最多带走 3 张）

    @ViewBuilder
    private var islandSuitcaseStage: some View {
        if !batchSix.isEmpty {
            let maxSlots = min(3, batchSix.count)
            VStack(spacing: 14) {
                HStack {
                    Label("行李箱已装 \(selectedBatchIDs.count) / \(maxSlots) 张", systemImage: "suitcase.rolling.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(PPTheme.accentBlue)
                    Spacer()
                    Button("全都要留") {
                        for s in batchSix { ledger.markKept(s.id, recordUndo: true) }
                        HapticEngine.shared.keepConfirmed()
                        dealNextBatchOfSix()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(PPTheme.keepGreen)
                }
                .padding(14)
                .frostedGlassCard(cornerRadius: 16)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(batchSix) { item in
                        let isPacked = selectedBatchIDs.contains(item.id)
                        Button {
                            HapticEngine.shared.thresholdTick()
                            withAnimation(PPTheme.springSnappy) {
                                if isPacked {
                                    selectedBatchIDs.remove(item.id)
                                } else if selectedBatchIDs.count < maxSlots {
                                    selectedBatchIDs.insert(item.id)
                                }
                            }
                        } label: {
                            GeometryReader { geo in
                                ZStack(alignment: .topTrailing) {
                                    AsyncThumbnailSquare(assetID: item.id, library: library, size: geo.size.width)
                                    Image(systemName: isPacked ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundColor(isPacked ? PPTheme.accentBlue : .white)
                                        .background(Circle().fill(Color.black.opacity(0.25)))
                                        .padding(6)
                                }
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(isPacked ? PPTheme.accentBlue : Color.clear, lineWidth: 3)
                                )
                            }
                            .aspectRatio(0.82, contentMode: .fit)
                        }
                        .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 12))
                    }
                }

                Spacer(minLength: 0)

                Button {
                    commitSuitcaseBatch()
                } label: {
                    Text("带走选中的 \(selectedBatchIDs.count) 张，未选的放待删")
                        .font(.body.weight(.bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(PPTheme.accentBlue, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 16))
            }
        } else {
            gameCompletedView
        }
    }

    private func dealNextBatchOfSix() {
        let remaining = library.allStubs.filter { ledger.isUnreviewed($0.id) }.shuffled()
        withAnimation(PPTheme.springSmooth) {
            batchSix = Array(remaining.prefix(6))
            selectedBatchIDs = []
        }
    }

    private func commitSuitcaseBatch() {
        for item in batchSix {
            if selectedBatchIDs.contains(item.id) {
                ledger.markKept(item.id, recordUndo: true)
            } else {
                let bytes = library.asset(for: item.id).map { AssetXRayAnalyzer.quickEstimatedBytes(for: $0) } ?? 1_200_000
                ledger.stageForTrash(item.id, estimatedBytes: bytes, sourceTag: "孤岛行李箱淘汰", recordUndo: true)
            }
        }
        HapticEngine.shared.keepConfirmed()
        dealNextBatchOfSix()
    }

    // MARK: - ⑦ 解压戳泡泡（点破不要的照片，没破的全留）

    @ViewBuilder
    private var bubblePopStage: some View {
        if !batchSix.isEmpty {
            VStack(spacing: 14) {
                HStack {
                    Text("点破你不想要的照片泡泡（已戳破 \(selectedBatchIDs.count) 个）")
                        .font(.footnote.weight(.bold))
                        .foregroundColor(PPTheme.textPrimary)
                    Spacer()
                }
                .padding(14)
                .frostedGlassCard(cornerRadius: 16)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
                    ForEach(batchSix) { item in
                        let isPopped = selectedBatchIDs.contains(item.id)
                        Button {
                            HapticEngine.shared.trashStaged()
                            withAnimation(PPTheme.springSnappy) {
                                if isPopped {
                                    selectedBatchIDs.remove(item.id)
                                } else {
                                    selectedBatchIDs.insert(item.id)
                                }
                            }
                        } label: {
                            ZStack {
                                AsyncThumbnailSquare(assetID: item.id, library: library, size: 138)
                                    .clipShape(Circle())
                                    .overlay(
                                        Circle()
                                            .strokeBorder(
                                                LinearGradient(
                                                    colors: [.white.opacity(0.8), PPTheme.accentBlue.opacity(0.4)],
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing
                                                ),
                                                lineWidth: 3
                                            )
                                    )
                                    .scaleEffect(isPopped ? 0.78 : 1.0)
                                    .opacity(isPopped ? 0.28 : 1.0)

                                if isPopped {
                                    Label("已戳破 · 待删", systemImage: "burst.fill")
                                        .font(.caption.weight(.bold))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(PPTheme.deleteRed, in: Capsule())
                                }
                            }
                        }
                        .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 70))
                    }
                }

                Spacer(minLength: 0)

                Button {
                    for item in batchSix {
                        if selectedBatchIDs.contains(item.id) {
                            let bytes = library.asset(for: item.id).map { AssetXRayAnalyzer.quickEstimatedBytes(for: $0) } ?? 1_200_000
                            ledger.stageForTrash(item.id, estimatedBytes: bytes, sourceTag: "解压戳泡泡", recordUndo: true)
                        } else {
                            ledger.markKept(item.id, recordUndo: true)
                        }
                    }
                    HapticEngine.shared.keepConfirmed()
                    dealNextBatchOfSix()
                } label: {
                    Text("戳破的 \(selectedBatchIDs.count) 张放待删，其余全保留")
                        .font(.body.weight(.bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(PPTheme.accentBlue, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 16))
            }
        } else {
            gameCompletedView
        }
    }

    // MARK: - ⑧ 1 秒闪现记忆

    @ViewBuilder
    private var flashMemoryStage: some View {
        if let stub = currentStub {
            VStack(spacing: 14) {
                ZStack {
                    GamePhotoPreviewCard(assetID: stub.id, library: library)
                        .blur(radius: isFlashHidden ? 24 : 0)

                    if isFlashHidden {
                        VStack(spacing: 12) {
                            Image(systemName: "eye.slash.fill")
                                .font(.largeTitle)
                                .foregroundColor(.white)
                            Text("1 秒时间到！")
                                .font(.title3.weight(.bold))
                                .foregroundColor(.white)
                            Text("刚才那张照片给你留下深刻印象了吗？")
                                .font(.footnote)
                                .foregroundColor(.white.opacity(0.9))

                            Button("再看 1 秒") {
                                triggerFlashReveal()
                            }
                            .font(.caption.weight(.bold))
                            .foregroundColor(PPTheme.accentBlue)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Color.white, in: Capsule())
                        }
                        .padding(24)
                        .photoOverlayFrost(cornerRadius: 22)
                        .transition(.opacity)
                    }
                }

                HStack(spacing: 12) {
                    Button {
                        flashTask?.cancel()
                        commitSingleDecision(keep: false)
                    } label: {
                        Text("转头就忘 · 放待删")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(PPTheme.deleteRed, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 16))

                    Button {
                        flashTask?.cancel()
                        commitSingleDecision(keep: true)
                    } label: {
                        Text("印象深刻 · 保留")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(PPTheme.keepGreen, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 16))
                }
            }
        } else {
            gameCompletedView
        }
    }

    private func triggerFlashReveal() {
        flashTask?.cancel()
        withAnimation(.easeOut(duration: 0.15)) {
            isFlashHidden = false
        }
        flashTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_250_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(PPTheme.springSmooth) {
                isFlashHidden = true
            }
        }
    }

    // MARK: - ⑨ 去留拔河赛

    @ViewBuilder
    private var tugOfWarStage: some View {
        if let stub = currentStub {
            VStack(spacing: 14) {
                GamePhotoPreviewCard(assetID: stub.id, library: library)

                VStack(spacing: 12) {
                    HStack {
                        Text("放入待删")
                            .font(.caption.weight(.bold))
                            .foregroundColor(PPTheme.deleteRed)
                        Spacer()
                        Text("连点按钮拉过终点线（\(tugScore) / ±4）")
                            .font(.caption2)
                            .foregroundColor(PPTheme.textSecondary)
                        Spacer()
                        Text("保留下来")
                            .font(.caption.weight(.bold))
                            .foregroundColor(PPTheme.keepGreen)
                    }

                    GeometryReader { geo in
                        let norm = CGFloat(tugScore + 4) / 8.0 // 0...1
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [PPTheme.deleteRed.opacity(0.28), Color.gray.opacity(0.15), PPTheme.keepGreen.opacity(0.28)],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(height: 14)

                            Circle()
                                .fill(PPTheme.accentBlue)
                                .frame(width: 26, height: 26)
                                .shadow(color: PPTheme.accentBlue.opacity(0.3), radius: 5, y: 2)
                                .offset(x: max(0, min(geo.size.width - 26, norm * (geo.size.width - 26))))
                        }
                    }
                    .frame(height: 28)

                    HStack(spacing: 12) {
                        Button {
                            stepTug(delta: -1)
                        } label: {
                            Text("👈 往删除拉")
                                .font(.subheadline.weight(.bold))
                                .foregroundColor(PPTheme.deleteRed)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(PPTheme.deleteRed.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 14))

                        Button {
                            stepTug(delta: 1)
                        } label: {
                            Text("往保留拉 👉")
                                .font(.subheadline.weight(.bold))
                                .foregroundColor(PPTheme.keepGreen)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(PPTheme.keepGreen.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 14))
                    }
                }
                .padding(16)
                .frostedGlassCard(cornerRadius: 20)
            }
        } else {
            gameCompletedView
        }
    }

    private func stepTug(delta: Int) {
        HapticEngine.shared.thresholdTick()
        withAnimation(PPTheme.springSnappy) {
            tugScore += delta
        }
        if tugScore >= 4 {
            commitSingleDecision(keep: true)
        } else if tugScore <= -4 {
            commitSingleDecision(keep: false)
        }
    }

    // MARK: - ⑩ 凑够 50MB 空间瘦身挑战

    @ViewBuilder
    private var spaceTargetStage: some View {
        let ratio = min(1.0, Double(collectedChallengeBytes) / Double(targetChallengeBytes))
        VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(
                        ratio >= 1.0 ? "挑战成功！已凑满目标空间 🎉" : "目标：凑满 50 MB 待删空间",
                        systemImage: ratio >= 1.0 ? "checkmark.seal.fill" : "flame.fill"
                    )
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(ratio >= 1.0 ? PPTheme.keepGreen : PPTheme.accentBlue)

                    Spacer()

                    Text("\(ByteFormatterUtil.format(bytes: collectedChallengeBytes)) / 50 MB")
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundColor(PPTheme.textSecondary)
                        .numericRollTransition()
                }

                ProgressView(value: ratio)
                    .tint(ratio >= 1.0 ? PPTheme.keepGreen : PPTheme.accentBlue)
            }
            .padding(15)
            .frostedGlassCard(cornerRadius: 18)

            if let stub = currentStub {
                GamePhotoPreviewCard(assetID: stub.id, library: library)

                HStack(spacing: 12) {
                    Button {
                        commitSingleDecision(keep: true)
                    } label: {
                        Text("舍不得，保留")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(PPTheme.textPrimary)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 16))

                    Button {
                        commitSingleDecision(keep: false)
                    } label: {
                        Text("放入待删 (+\(ByteFormatterUtil.format(bytes: currentBytes)))")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(PPTheme.accentBlue, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 16))
                }
            } else {
                gameCompletedView
            }
        }
    }

    // MARK: - 通用完成视图

    private var gameCompletedView: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "party.popper.fill")
                .font(.largeTitle)
                .foregroundColor(PPTheme.accentBlue)
            Text("没有更多未整理的照片啦！")
                .font(.title3.weight(.bold))
                .foregroundColor(PPTheme.textPrimary)
            Text("刚才挑出来不要的照片都在“待删”页面里，随时可以去检查或清理。")
                .font(.subheadline)
                .foregroundColor(PPTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 30)

            Button {
                dismiss()
            } label: {
                Text("返回趣味挑图中心")
                    .font(.body.weight(.semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 28)
                    .frame(minHeight: 48)
                    .background(PPTheme.accentBlue, in: Capsule())
            }
            .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 24))
            Spacer()
        }
    }
}

/// 小游戏专用自适应高清预览卡片
private struct GamePhotoPreviewCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let assetID: String
    @ObservedObject var library: PhotoLibraryService

    @State private var image: UIImage?
    @State private var reqID: PHImageRequestID?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(colorScheme == .dark ? Color(white: 0.10) : Color(white: 0.94))

            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .transition(.opacity)
            } else {
                ProgressView()
                    .tint(PPTheme.accentBlue)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .task(id: assetID) {
            library.cancelImageRequest(reqID)
            image = nil
            reqID = library.requestProgressiveImage(for: assetID) { loaded, _ in
                guard let loaded else { return }
                withAnimation(.easeOut(duration: 0.15)) {
                    self.image = loaded
                }
            }
        }
        .onDisappear {
            library.cancelImageRequest(reqID)
            reqID = nil
        }
    }
}
