import SwiftUI

/// 同刻双图同步缩放守擂 PK 视图：双指放大任一画面，另一画面实时同步同一焦点坐标
struct ArenaDuelView: View {
    let cluster: MomentCluster
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var ledger: DecisionLedgerStore

    @StateObject private var vm: ArenaDuelViewModel
    @Environment(\.dismiss) private var dismiss

    init(cluster: MomentCluster, library: PhotoLibraryService, ledger: DecisionLedgerStore) {
        self.cluster = cluster
        self.library = library
        self.ledger = ledger
        _vm = StateObject(wrappedValue: ArenaDuelViewModel(cluster: cluster, library: library, ledger: ledger))
    }

    var body: some View {
        ZStack {
            Color(red: 0.04, green: 0.05, blue: 0.08)
                .ignoresSafeArea()

            VStack(spacing: 10) {
                topBar

                if vm.isFinished {
                    arenaSummaryView
                } else if let champ = vm.champion, let chall = vm.challenger {
                    // 上半屏：当前擂主
                    duelSlotView(
                        roleTitle: "当前擂主 👑",
                        roleColor: Color(red: 1.0, green: 0.82, blue: 0.40),
                        stub: champ,
                        xray: vm.championXRay,
                        buttonTitle: "👑 选上方守擂（淘汰下方）",
                        onPickWinner: { vm.crownChampionKeepTop() }
                    )

                    // 中间非零和自主控制带：支持双留、缩放提示、双弃
                    centerControlStrip

                    // 下半屏：当前挑战者
                    duelSlotView(
                        roleTitle: "挑战者 ⚡️",
                        roleColor: Color(red: 0.35, green: 0.78, blue: 0.98),
                        stub: chall,
                        xray: vm.challengerXRay,
                        buttonTitle: "⚡️ 选下方夺擂（淘汰上方）",
                        onPickWinner: { vm.crownChallengerKeepBottom() }
                    )
                } else if let solo = vm.champion {
                    // 末帧独审态：前序成对双弃后仅剩最后 1 张未审候选，由用户亲眼确认去留
                    finalSoloInspectionView(stub: solo)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 34, height: 34)
                    .background(Color.white.opacity(0.1), in: Circle())
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("同刻同步缩放擂台")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(.white)
                Text(vm.isFinished ? "本组比选已完成" : "候场挑战 \(vm.remainingChallengersCount) 张 · 双指缩放联动对焦")
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.65))
            }

            Spacer()

            if vm.syncScale > 1.05 {
                Button {
                    vm.resetZoom()
                } label: {
                    Text(String(format: "%.1fx 重置", vm.syncScale))
                        .font(.caption2.weight(.bold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(Color(red: 1.0, green: 0.82, blue: 0.40), in: Capsule())
                }
            }

            Button {
                vm.undoLastArenaAction()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(vm.canUndo ? .white : .white.opacity(0.25))
                    .frame(width: 34, height: 34)
                    .background(Color.white.opacity(0.1), in: Circle())
            }
            .disabled(!vm.canUndo)
        }
        .padding(.top, 6)
    }

    private func duelSlotView(
        roleTitle: String,
        roleColor: Color,
        stub: AssetStub,
        xray: AssetXRayReport?,
        buttonTitle: String,
        onPickWinner: @escaping () -> Void
    ) -> some View {
        ZStack {
            SyncZoomImageView(
                assetID: stub.id,
                library: library,
                scale: $vm.syncScale,
                normalizedOffset: $vm.syncNormalizedOffset
            )

            VStack {
                HStack {
                    Text(roleTitle)
                        .font(.caption2.weight(.heavy))
                        .foregroundColor(.black)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(roleColor, in: Capsule())

                    Spacer()

                    if let xray {
                        Text("\(xray.formattedSize) · \(xray.sharpnessHint)")
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.62), in: Capsule())
                    }
                }
                .padding(10)

                Spacer()

                HStack {
                    Spacer()
                    Button(action: onPickWinner) {
                        Text(buttonTitle)
                            .font(.caption.weight(.bold))
                            .foregroundColor(.black)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(roleColor, in: Capsule())
                            .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
                    }
                    Spacer()
                }
                .padding(.bottom, 10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(roleColor.opacity(0.45), lineWidth: 1.5)
        )
    }

    private var centerControlStrip: some View {
        HStack(spacing: 12) {
            Button {
                vm.keepBothAndAdvance()
            } label: {
                Label("两张都留", systemImage: "heart.circle.fill")
                    .font(.caption.weight(.bold))
                    .foregroundColor(Color(red: 0.18, green: 0.90, blue: 0.62))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color(red: 0.18, green: 0.90, blue: 0.62).opacity(0.14), in: Capsule())
            }

            Spacer()

            Text("双击或双指同步放大验焦")
                .font(.caption2)
                .foregroundColor(.white.opacity(0.5))

            Spacer()

            Button {
                vm.trashBothAndAdvance()
            } label: {
                Label("两张都弃", systemImage: "trash.circle.fill")
                    .font(.caption.weight(.bold))
                    .foregroundColor(Color(red: 1.0, green: 0.38, blue: 0.46))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color(red: 1.0, green: 0.38, blue: 0.46).opacity(0.14), in: Capsule())
            }
        }
        .padding(.horizontal, 4)
    }

    private func finalSoloInspectionView(stub: AssetStub) -> some View {
        VStack(spacing: 12) {
            ZStack {
                SyncZoomImageView(
                    assetID: stub.id,
                    library: library,
                    scale: $vm.syncScale,
                    normalizedOffset: $vm.syncNormalizedOffset
                )

                VStack {
                    HStack {
                        Text("末帧独审 · 请亲眼裁决最后一张")
                            .font(.caption2.weight(.heavy))
                            .foregroundColor(.black)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color(red: 1.0, green: 0.82, blue: 0.40), in: Capsule())

                        Spacer()

                        if let xray = vm.championXRay {
                            Text("\(xray.formattedSize) · \(xray.sharpnessHint)")
                                .font(.caption2.weight(.semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(Color.black.opacity(0.62), in: Capsule())
                        }
                    }
                    .padding(12)
                    Spacer()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Color(red: 1.0, green: 0.82, blue: 0.40).opacity(0.45), lineWidth: 1.5)
            )

            HStack(spacing: 14) {
                Button {
                    vm.trashFinalSoloSurvivor()
                } label: {
                    Label("这一张也淘汰", systemImage: "trash.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color(red: 0.92, green: 0.28, blue: 0.38), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                Button {
                    vm.keepFinalSoloSurvivor()
                } label: {
                    Label("保留最后这张", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color(red: 0.18, green: 0.90, blue: 0.62), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
    }

    private var arenaSummaryView: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "crown.fill")
                .font(.system(size: 48))
                .foregroundColor(Color(red: 1.0, green: 0.82, blue: 0.40))

            if let finalChamp = vm.champion {
                AsyncThumbnailSquare(assetID: finalChamp.id, library: library, size: 128)
            }

            Text("同刻连拍自主裁决完成")
                .font(.title3.weight(.bold))
                .foregroundColor(.white)

            Text("本组保留 **\(vm.keptCountInArena)** 张精选瞬间，淘汰 **\(vm.trashedCountInArena)** 张移入暂存保险箱。")
                .font(.subheadline)
                .foregroundColor(.white.opacity(0.75))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)

            HStack(spacing: 14) {
                if vm.canUndo {
                    Button {
                        vm.undoLastArenaAction()
                    } label: {
                        Text("撤回上一步")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 12)
                            .background(Color.white.opacity(0.12), in: Capsule())
                    }
                }

                Button {
                    dismiss()
                } label: {
                    Text("完成并返回")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                        .background(Color(red: 0.18, green: 0.90, blue: 0.62), in: Capsule())
                }
            }
            Spacer()
        }
    }
}
