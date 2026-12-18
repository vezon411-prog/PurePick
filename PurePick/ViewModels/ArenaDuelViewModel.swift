import Foundation
import SwiftUI
import CoreGraphics

/// 非零和同刻守擂比选状态机：支持选A守擂、选B夺擂、双留晋级、双弃淘汰及多步原子撤销
@MainActor
final class ArenaDuelViewModel: ObservableObject {
    private let library: PhotoLibraryService
    private let ledger: DecisionLedgerStore

    @Published private(set) var champion: AssetStub?
    @Published private(set) var challenger: AssetStub?
    @Published private(set) var waitingQueue: [AssetStub] = []

    @Published private(set) var championXRay: AssetXRayReport?
    @Published private(set) var challengerXRay: AssetXRayReport?

    // 双图同步联动缩放与归一化平移状态
    @Published var syncScale: CGFloat = 1.0
    @Published var syncNormalizedOffset: CGSize = .zero

    @Published private(set) var isFinished: Bool = false
    @Published private(set) var keptCountInArena: Int = 0
    @Published private(set) var trashedCountInArena: Int = 0

    private struct LedgerMutationSnapshot {
        let assetID: String
        let previousState: PreviousDecisionState
        let wasUnreviewed: Bool
    }

    private struct ArenaStepSnapshot {
        let champion: AssetStub?
        let challenger: AssetStub?
        let waitingQueue: [AssetStub]
        let isFinished: Bool
        let keptCount: Int
        let trashedCount: Int
        let mutations: [LedgerMutationSnapshot]
    }

    private var historyStack: [ArenaStepSnapshot] = []
    private var pairXRayTask: Task<Void, Never>?

    var canUndo: Bool { !historyStack.isEmpty }

    var remainingChallengersCount: Int { waitingQueue.count }

    init(cluster: MomentCluster, library: PhotoLibraryService, ledger: DecisionLedgerStore) {
        self.library = library
        self.ledger = ledger

        var pool = cluster.assets
        self.champion = pool.isEmpty ? nil : pool.removeFirst()
        self.challenger = pool.isEmpty ? nil : pool.removeFirst()
        self.waitingQueue = pool

        if self.challenger == nil {
            self.isFinished = true
        }
        refreshPairXRay()
    }

    func resetZoom() {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
            syncScale = 1.0
            syncNormalizedOffset = .zero
        }
    }

    // MARK: - 四种完全自主的守擂裁决动作

    /// 动作 1：上方擂主胜出 -> 挑战者移入暂存保险箱，下一张挑战者补位
    func crownChampionKeepTop() {
        guard let champ = champion, let chall = challenger else { return }
        HapticEngine.shared.arenaChampionCrowned()

        var mutations: [LedgerMutationSnapshot] = []
        mutations.append(captureBeforeMutation(chall.id))
        stageLoserToTrash(chall)

        var newKept = keptCountInArena
        let newTrashed = trashedCountInArena + 1

        if waitingQueue.isEmpty {
            // 最后一轮结束：最终守擂者正式标记为保留
            mutations.append(captureBeforeMutation(champ.id))
            ledger.markKept(champ.id, recordUndo: false)
            newKept += 1
            pushHistory(mutations: mutations)
            trashedCountInArena = newTrashed
            keptCountInArena = newKept
            challenger = nil
            isFinished = true
        } else {
            pushHistory(mutations: mutations)
            trashedCountInArena = newTrashed
            challenger = waitingQueue.removeFirst()
            resetZoom()
            refreshPairXRay()
        }
    }

    /// 动作 2：下方挑战者夺擂 -> 原擂主移入暂存保险箱，挑战者登顶成为新擂主
    func crownChallengerKeepBottom() {
        guard let champ = champion, let chall = challenger else { return }
        HapticEngine.shared.arenaChampionCrowned()

        var mutations: [LedgerMutationSnapshot] = []
        mutations.append(captureBeforeMutation(champ.id))
        stageLoserToTrash(champ)

        var newKept = keptCountInArena
        let newTrashed = trashedCountInArena + 1

        if waitingQueue.isEmpty {
            mutations.append(captureBeforeMutation(chall.id))
            ledger.markKept(chall.id, recordUndo: false)
            newKept += 1
            pushHistory(mutations: mutations)
            champion = chall
            challenger = nil
            trashedCountInArena = newTrashed
            keptCountInArena = newKept
            isFinished = true
        } else {
            pushHistory(mutations: mutations)
            champion = chall
            challenger = waitingQueue.removeFirst()
            trashedCountInArena = newTrashed
            resetZoom()
            refreshPairXRay()
        }
    }

    /// 动作 3：两张都喜欢（双留晋级 ❤️❤️） -> 挑战者直接安全保留，擂主继续守擂迎战下一张
    func keepBothAndAdvance() {
        guard let champ = champion, let chall = challenger else { return }
        HapticEngine.shared.keepConfirmed()

        var mutations: [LedgerMutationSnapshot] = []
        mutations.append(captureBeforeMutation(chall.id))
        ledger.markKept(chall.id, recordUndo: false)

        var newKept = keptCountInArena + 1

        if waitingQueue.isEmpty {
            mutations.append(captureBeforeMutation(champ.id))
            ledger.markKept(champ.id, recordUndo: false)
            newKept += 1
            pushHistory(mutations: mutations)
            keptCountInArena = newKept
            challenger = nil
            isFinished = true
        } else {
            pushHistory(mutations: mutations)
            keptCountInArena = newKept
            challenger = waitingQueue.removeFirst()
            resetZoom()
            refreshPairXRay()
        }
    }

    /// 动作 4：两张全是废片（双弃淘汰 🗑🗑） -> 两张均送入暂存保险箱，从队列取下两张
    func trashBothAndAdvance() {
        guard let champ = champion, let chall = challenger else { return }
        HapticEngine.shared.trashStaged()

        var mutations: [LedgerMutationSnapshot] = []
        mutations.append(captureBeforeMutation(champ.id))
        mutations.append(captureBeforeMutation(chall.id))
        stageLoserToTrash(champ)
        stageLoserToTrash(chall)

        let newTrashed = trashedCountInArena + 2

        if waitingQueue.isEmpty {
            pushHistory(mutations: mutations)
            trashedCountInArena = newTrashed
            champion = nil
            challenger = nil
            isFinished = true
        } else if waitingQueue.count == 1 {
            // 仅剩最后 1 张未见面的候选：进入“末帧独审态”，必须由用户亲眼检视后决定保留或淘汰，绝不盲留！
            let lastSurvivor = waitingQueue.removeFirst()
            pushHistory(mutations: mutations)
            champion = lastSurvivor
            challenger = nil
            trashedCountInArena = newTrashed
            isFinished = false
            resetZoom()
            refreshPairXRay()
        } else {
            pushHistory(mutations: mutations)
            champion = waitingQueue.removeFirst()
            challenger = waitingQueue.removeFirst()
            trashedCountInArena = newTrashed
            resetZoom()
            refreshPairXRay()
        }
    }

    /// 末帧独审态动作 A：确认保留最后一张独苗
    func keepFinalSoloSurvivor() {
        guard let solo = champion, challenger == nil, !isFinished else { return }
        HapticEngine.shared.keepConfirmed()
        let mutation = captureBeforeMutation(solo.id)
        ledger.markKept(solo.id, recordUndo: false)
        pushHistory(mutations: [mutation])
        keptCountInArena += 1
        isFinished = true
    }

    /// 末帧独审态动作 B：确认将最后一张独苗也送入暂存保险箱
    func trashFinalSoloSurvivor() {
        guard let solo = champion, challenger == nil, !isFinished else { return }
        HapticEngine.shared.trashStaged()
        let mutation = captureBeforeMutation(solo.id)
        stageLoserToTrash(solo)
        pushHistory(mutations: [mutation])
        trashedCountInArena += 1
        champion = nil
        isFinished = true
    }

    /// 擂台内多步原子撤销
    func undoLastArenaAction() {
        guard let snapshot = historyStack.popLast() else { return }
        HapticEngine.shared.undoTriggered()

        // 逆序回滚本次动作对持久化账本的所有修改
        for mutation in snapshot.mutations.reversed() {
            ledger.restoreState(
                for: mutation.assetID,
                to: mutation.previousState,
                decrementReviewed: mutation.wasUnreviewed
            )
        }

        self.champion = snapshot.champion
        self.challenger = snapshot.challenger
        self.waitingQueue = snapshot.waitingQueue
        self.isFinished = snapshot.isFinished
        self.keptCountInArena = snapshot.keptCount
        self.trashedCountInArena = snapshot.trashedCount
        resetZoom()
        refreshPairXRay()
    }

    // MARK: - 内部辅助

    private func captureBeforeMutation(_ assetID: String) -> LedgerMutationSnapshot {
        LedgerMutationSnapshot(
            assetID: assetID,
            previousState: ledger.currentState(of: assetID),
            wasUnreviewed: ledger.isUnreviewed(assetID)
        )
    }

    private func pushHistory(mutations: [LedgerMutationSnapshot]) {
        historyStack.append(
            ArenaStepSnapshot(
                champion: champion,
                challenger: challenger,
                waitingQueue: waitingQueue,
                isFinished: isFinished,
                keptCount: keptCountInArena,
                trashedCount: trashedCountInArena,
                mutations: mutations
            )
        )
    }

    private func stageLoserToTrash(_ stub: AssetStub) {
        let bytes: Int64
        if stub.id == championXRay?.assetID, let b = championXRay?.fileSizeBytes {
            bytes = b
        } else if stub.id == challengerXRay?.assetID, let b = challengerXRay?.fileSizeBytes {
            bytes = b
        } else if let phAsset = library.asset(for: stub.id) {
            bytes = AssetXRayAnalyzer.quickEstimatedBytes(for: phAsset)
        } else {
            bytes = 0
        }
        ledger.stageForTrash(stub.id, estimatedBytes: bytes, sourceTag: "连拍对比淘汰", recordUndo: false)
    }

    private func refreshPairXRay() {
        pairXRayTask?.cancel()
        let champID = champion?.id
        let challID = challenger?.id
        championXRay = nil
        challengerXRay = nil

        pairXRayTask = Task { [weak self] in
            guard let self else { return }
            if let champID, let asset = self.library.asset(for: champID) {
                let report = await AssetXRayAnalyzer.shared.analyze(asset: asset)
                guard !Task.isCancelled else { return }
                if self.champion?.id == champID {
                    self.championXRay = report
                }
            }
            if let challID, let asset = self.library.asset(for: challID) {
                let report = await AssetXRayAnalyzer.shared.analyze(asset: asset)
                guard !Task.isCancelled else { return }
                if self.challenger?.id == challID {
                    self.challengerXRay = report
                }
            }
        }
    }
}
