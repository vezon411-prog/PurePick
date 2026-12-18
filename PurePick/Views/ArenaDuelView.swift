import SwiftUI

/// 同刻双图同步缩放比选视图（清冷雾面玻璃风：上下分屏清晰明了，联动放大立判高下）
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
            NordicCanvasBackground()

            VStack(spacing: 10) {
                topBar

                if vm.isFinished {
                    arenaSummaryView
                } else if let champ = vm.champion, let chall = vm.challenger {
                    duelSlotView(
                        roleTitle: "上方 · 当前保留候选",
                        accent: PPTheme.iceSilver,
                        stub: champ,
                        xray: vm.championXRay,
                        buttonTitle: "✓ 选上方（淘汰下方）",
                        onPickWinner: { vm.crownChampionKeepTop() }
                    )

                    centerControlStrip

                    duelSlotView(
                        roleTitle: "下方 · 对比照片",
                        accent: PPTheme.frostBlue,
                        stub: chall,
                        xray: vm.challengerXRay,
                        buttonTitle: "✓ 选下方（淘汰上方）",
                        onPickWinner: { vm.crownChallengerKeepBottom() }
                    )
                } else if let solo = vm.champion {
                    finalSoloInspectionView(stub: solo)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(PPTheme.textPrimary)
                    .frame(width: 34, height: 34)
                    .frostedGlassCard(cornerRadius: 17, rimOpacity: 0.20)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("同刻双图对比")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(PPTheme.textPrimary)
                Text(vm.isFinished ? "本组已比选完成" : "剩余 \(vm.remainingChallengersCount) 张待对比 · 双指同步缩放")
                    .font(.caption2)
                    .foregroundColor(PPTheme.textSecondary)
            }

            Spacer()

            if vm.syncScale > 1.05 {
                Button {
                    vm.resetZoom()
                } label: {
                    Text(String(format: "%.1fx 复位", vm.syncScale))
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundColor(Color(red: 0.05, green: 0.07, blue: 0.10))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(PPTheme.iceSilver, in: Capsule())
                }
            }

            Button {
                vm.undoLastArenaAction()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(vm.canUndo ? PPTheme.textPrimary : PPTheme.textMuted.opacity(0.4))
                    .frame(width: 34, height: 34)
                    .frostedGlassCard(cornerRadius: 17, rimOpacity: 0.18)
            }
            .disabled(!vm.canUndo)
        }
        .padding(.top, 6)
    }

    private func duelSlotView(
        roleTitle: String,
        accent: Color,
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
                        .font(.caption2.weight(.medium))
                        .foregroundColor(PPTheme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6))

                    Spacer()

                    if let xray {
                        Text("\(xray.formattedSize) · \(xray.sharpnessHint)")
                            .font(.caption2.monospacedDigit())
                            .foregroundColor(PPTheme.textPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                }
                .padding(10)

                Spacer()

                Button(action: onPickWinner) {
                    Text(buttonTitle)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(PPTheme.textPrimary)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 9)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(
                            Capsule().strokeBorder(accent.opacity(0.55), lineWidth: 1.0)
                        )
                        .shadow(color: .black.opacity(0.28), radius: 8, y: 3)
                }
                .padding(.bottom, 10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(accent.opacity(0.28), lineWidth: 0.8)
        )
    }

    private var centerControlStrip: some View {
        HStack(spacing: 12) {
            Button {
                vm.keepBothAndAdvance()
            } label: {
                Label("两张都留", systemImage: "checkmark.circle")
                    .font(.caption.weight(.medium))
                    .foregroundColor(PPTheme.keepMint)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7)
                    .frostedGlassCard(cornerRadius: 16, rimOpacity: 0.18)
            }

            Spacer()

            Text("双击或双指联动放大")
                .font(.caption2)
                .foregroundColor(PPTheme.textMuted)

            Spacer()

            Button {
                vm.trashBothAndAdvance()
            } label: {
                Label("两张都删", systemImage: "trash")
                    .font(.caption.weight(.medium))
                    .foregroundColor(PPTheme.trashRose)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7)
                    .frostedGlassCard(cornerRadius: 16, rimOpacity: 0.18)
            }
        }
    }

    private func finalSoloInspectionView(stub: AssetStub) -> some View {
        VStack(spacing: 14) {
            ZStack {
                SyncZoomImageView(
                    assetID: stub.id,
                    library: library,
                    scale: $vm.syncScale,
                    normalizedOffset: $vm.syncNormalizedOffset
                )

                VStack {
                    HStack {
                        Text("最后 1 张候选 · 请确认去留")
                            .font(.caption2.weight(.medium))
                            .foregroundColor(PPTheme.textPrimary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())

                        Spacer()

                        if let xray = vm.championXRay {
                            Text("\(xray.formattedSize) · \(xray.sharpnessHint)")
                                .font(.caption2.monospacedDigit())
                                .foregroundColor(PPTheme.textPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(.ultraThinMaterial, in: Capsule())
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
                    .strokeBorder(Color.white.opacity(0.20), lineWidth: 0.8)
            )

            HStack(spacing: 12) {
                Button {
                    vm.trashFinalSoloSurvivor()
                } label: {
                    Label("移入暂存箱", systemImage: "trash")
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(PPTheme.trashRose)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .frostedGlassCard(cornerRadius: 16, rimOpacity: 0.20)
                }

                Button {
                    vm.keepFinalSoloSurvivor()
                } label: {
                    Label("保留这张", systemImage: "checkmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(Color(red: 0.05, green: 0.07, blue: 0.10))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(PPTheme.iceSilver, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
        }
    }

    private var arenaSummaryView: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "checkmark.seal")
                .font(.system(size: 44, weight: .light))
                .foregroundColor(PPTheme.iceSilver)

            if let finalChamp = vm.champion {
                AsyncThumbnailSquare(assetID: finalChamp.id, library: library, size: 124)
            }

            Text("本组连拍比选完成")
                .font(.title3.weight(.semibold))
                .foregroundColor(PPTheme.textPrimary)

            Text("保留 **\(vm.keptCountInArena)** 张，移入暂存箱 **\(vm.trashedCountInArena)** 张。")
                .font(.subheadline)
                .foregroundColor(PPTheme.textSecondary)

            HStack(spacing: 14) {
                if vm.canUndo {
                    Button {
                        vm.undoLastArenaAction()
                    } label: {
                        Text("撤回上一步")
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(PPTheme.textPrimary)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 12)
                            .frostedGlassCard(cornerRadius: 22, rimOpacity: 0.20)
                    }
                }

                Button {
                    dismiss()
                } label: {
                    Text("完成返回")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(Color(red: 0.05, green: 0.07, blue: 0.10))
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                        .background(PPTheme.iceSilver, in: Capsule())
                }
            }
            Spacer()
        }
    }
}
