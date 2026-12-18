import SwiftUI

/// 相似连拍上下放大对比页（App Store 通透配色 + 沉浸式液态玻璃状态栏 + 双指同步缩放对比细节）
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
                if vm.isFinished {
                    arenaSummaryView
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                } else if let champ = vm.champion, let chall = vm.challenger {
                    duelSlotView(
                        roleTitle: "上方照片",
                        accent: PPTheme.accentBlue,
                        stub: champ,
                        xray: vm.championXRay,
                        buttonTitle: "✓ 留上面这张（删下面）",
                        onPickWinner: {
                            withAnimation(PPTheme.springSmooth) {
                                vm.crownChampionKeepTop()
                            }
                        }
                    )

                    centerControlStrip

                    duelSlotView(
                        roleTitle: "下方照片",
                        accent: PPTheme.keepGreen,
                        stub: chall,
                        xray: vm.challengerXRay,
                        buttonTitle: "✓ 留下面这张（删上面）",
                        onPickWinner: {
                            withAnimation(PPTheme.springSmooth) {
                                vm.crownChallengerKeepBottom()
                            }
                        }
                    )
                } else if let solo = vm.champion {
                    finalSoloInspectionView(stub: solo)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 10)
            .animation(PPTheme.springSmooth, value: vm.isFinished)
            .animation(PPTheme.springSmooth, value: vm.champion?.id)
            .animation(PPTheme.springSmooth, value: vm.challenger?.id)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            GlassStatusHeaderBar {
                topBarContent
            }
        }
    }

    private var topBarContent: some View {
        HStack(spacing: 12) {
            Button {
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
            .accessibilityIdentifier("arena_close_btn")
            .accessibilityLabel("关闭相似连拍对比")

            VStack(alignment: .leading, spacing: 2) {
                Text("相似连拍对比")
                    .font(.headline.weight(.bold))
                    .foregroundColor(PPTheme.textPrimary)
                Text(vm.isFinished ? "这一组已挑选完成" : "还剩 \(vm.remainingChallengersCount) 张待比 · 双指同步放大看细节")
                    .font(.caption)
                    .foregroundColor(PPTheme.textSecondary)
                    .numericRollTransition()
            }

            Spacer()

            if vm.syncScale > 1.05 {
                Button {
                    vm.resetZoom()
                } label: {
                    Text(String(format: "%.1fx 还原", vm.syncScale))
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 34)
                        .background(PPTheme.accentBlue, in: Capsule())
                }
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 17))
                .frame(minWidth: 44, minHeight: 44)
                .transition(.scale.combined(with: .opacity))
                .accessibilityLabel("还原缩放比例")
            }

            Button {
                withAnimation(PPTheme.springSmooth) {
                    vm.undoLastArenaAction()
                }
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(vm.canUndo ? PPTheme.accentBlue : PPTheme.textMuted)
                    .frame(width: 38, height: 38)
                    .background(Color.primary.opacity(0.06), in: Circle())
            }
            .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 19))
            .frame(minWidth: 44, minHeight: 44)
            .disabled(!vm.canUndo)
            .accessibilityLabel("撤回上一步")
        }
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
                        .font(.caption2.weight(.bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .photoOverlayFrost(cornerRadius: 18)

                    Spacer()

                    if let xray {
                        Text("\(xray.formattedSize) · \(xray.sharpnessHint)")
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .photoOverlayFrost(cornerRadius: 18)
                    }
                }
                .padding(10)

                Spacer()

                Button(action: onPickWinner) {
                    Text(buttonTitle)
                        .font(.caption.weight(.bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 22)
                        .frame(minHeight: 42)
                        .background(accent, in: Capsule())
                        .shadow(color: accent.opacity(0.35), radius: 10, y: 4)
                }
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 21))
                .padding(.bottom, 12)
                .accessibilityLabel(buttonTitle)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(accent.opacity(0.28), lineWidth: 1.0)
        )
    }

    private var centerControlStrip: some View {
        HStack(spacing: 12) {
            Button {
                withAnimation(PPTheme.springSmooth) {
                    vm.keepBothAndAdvance()
                }
            } label: {
                Label("两张都留", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.bold))
                    .foregroundColor(PPTheme.keepGreen)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 40)
                    .background(PPTheme.keepGreen.opacity(0.12), in: Capsule())
            }
            .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 20))
            .accessibilityLabel("两张照片都保留")

            Spacer()

            Text("双击或双指同步放大")
                .font(.caption2)
                .foregroundColor(PPTheme.textSecondary)

            Spacer()

            Button {
                withAnimation(PPTheme.springSmooth) {
                    vm.trashBothAndAdvance()
                }
            } label: {
                Label("两张都删", systemImage: "trash.fill")
                    .font(.caption.weight(.bold))
                    .foregroundColor(PPTheme.deleteRed)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 40)
                    .background(PPTheme.deleteRed.opacity(0.12), in: Capsule())
            }
            .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 20))
            .accessibilityLabel("两张照片都放入待删清单")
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
                        Text("最后 1 张照片 · 请决定留还是删")
                            .font(.caption2.weight(.bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .photoOverlayFrost(cornerRadius: 18)

                        Spacer()

                        if let xray = vm.championXRay {
                            Text("\(xray.formattedSize) · \(xray.sharpnessHint)")
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .photoOverlayFrost(cornerRadius: 18)
                        }
                    }
                    .padding(12)
                    Spacer()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.6)
            )

            HStack(spacing: 12) {
                Button {
                    withAnimation(PPTheme.springSmooth) {
                        vm.trashFinalSoloSurvivor()
                    }
                } label: {
                    Label("放入待删", systemImage: "trash")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(PPTheme.deleteRed)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(PPTheme.deleteRed.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 16))

                Button {
                    withAnimation(PPTheme.springSmooth) {
                        vm.keepFinalSoloSurvivor()
                    }
                } label: {
                    Label("保留这张", systemImage: "checkmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(PPTheme.accentBlue, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 16))
            }
        }
    }

    private var arenaSummaryView: some View {
        VStack(spacing: 18) {
            Spacer()
            ZStack {
                Circle()
                    .fill(PPTheme.keepGreen.opacity(0.14))
                    .frame(width: 76, height: 76)
                Image(systemName: "checkmark.seal.fill")
                    .font(.largeTitle)
                    .foregroundColor(PPTheme.keepGreen)
            }
            .accessibilityHidden(true)

            if let finalChamp = vm.champion {
                AsyncThumbnailSquare(assetID: finalChamp.id, library: library, size: 124)
            }

            Text("这一组连拍已挑完")
                .font(.title3.weight(.bold))
                .foregroundColor(PPTheme.textPrimary)

            Text("保留了 **\(vm.keptCountInArena)** 张，放入待删 **\(vm.trashedCountInArena)** 张。")
                .font(.subheadline)
                .foregroundColor(PPTheme.textSecondary)

            HStack(spacing: 14) {
                if vm.canUndo {
                    Button {
                        withAnimation(PPTheme.springSmooth) {
                            vm.undoLastArenaAction()
                        }
                    } label: {
                        Text("撤回上一步")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(PPTheme.accentBlue)
                            .padding(.horizontal, 18)
                            .frame(minHeight: 46)
                            .background(PPTheme.accentBlue.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 23))
                }

                Button {
                    dismiss()
                } label: {
                    Text("完成返回")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 26)
                        .frame(minHeight: 46)
                        .background(PPTheme.accentBlue, in: Capsule())
                }
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 23))
            }
            Spacer()
        }
    }
}
