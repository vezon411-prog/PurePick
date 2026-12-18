import SwiftUI

/// 待删清单（原“暂存箱”改为直白易懂的“待删清单”：所有左滑淘汰的照片先放这里核对，点一下即可恢复，确认后再统一删除）
struct TrashVaultView: View {
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var ledger: DecisionLedgerStore

    @State private var inspectingEntry: StagedTrashEntry?
    @State private var isCommittingDelete: Bool = false
    @State private var showRescueAllConfirm: Bool = false
    @State private var alertMessage: String?

    private let gridColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                NordicCanvasBackground()

                if ledger.stagedTrash.isEmpty {
                    emptyVaultView
                        .transition(.opacity)
                } else {
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 16) {
                            safetyBanner

                            if library.systemScreenshotStubs(excludeFavorites: true).contains(where: { ledger.stagedTrash[$0.id] == nil }) {
                                ScreenshotQuickCleanCard(
                                    library: library,
                                    ledger: ledger,
                                    showWhenEmpty: false
                                )
                            }

                            LazyVGrid(columns: gridColumns, spacing: 10) {
                                ForEach(ledger.stagedTrashSorted) { entry in
                                    StagedTrashGridCell(
                                        entry: entry,
                                        library: library,
                                        onInspect: {
                                            HapticEngine.shared.thresholdTick()
                                            inspectingEntry = entry
                                        },
                                        onRescue: {
                                            HapticEngine.shared.keepConfirmed()
                                            withAnimation(PPTheme.springSnappy) {
                                                ledger.rescueFromTrash(entry.assetID, markAsKept: true)
                                            }
                                        }
                                    )
                                    .transition(.scale(scale: 0.88).combined(with: .opacity))
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 110)
                    }

                    bottomCommitBar
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(PPTheme.springSmooth, value: ledger.stagedTrash.count)
            .navigationTitle("待删清单")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                if !ledger.stagedTrash.isEmpty {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("全部恢复") {
                            showRescueAllConfirm = true
                        }
                        .font(.body.weight(.semibold))
                        .foregroundColor(PPTheme.accentBlue)
                        .frame(minWidth: 44, minHeight: 44)
                    }
                }
            }
            .confirmationDialog(
                "处理待删清单中的 \(ledger.stagedTrash.count) 张照片",
                isPresented: $showRescueAllConfirm,
                titleVisibility: .visible
            ) {
                Button("全部恢复并标记为保留") {
                    HapticEngine.shared.keepConfirmed()
                    withAnimation(PPTheme.springSmooth) {
                        ledger.rescueAllFromTrash(markAsKept: true)
                    }
                }
                Button("全部放回未整理列表（重新挑选）") {
                    HapticEngine.shared.undoTriggered()
                    withAnimation(PPTheme.springSmooth) {
                        ledger.rescueAllFromTrash(markAsKept: false)
                    }
                }
                Button("取消", role: .cancel) {}
            }
            .sheet(item: $inspectingEntry) { entry in
                StagedItemPreviewSheet(
                    entry: entry,
                    library: library,
                    onRescue: {
                        withAnimation(PPTheme.springSnappy) {
                            ledger.rescueFromTrash(entry.assetID, markAsKept: true)
                        }
                        inspectingEntry = nil
                    }
                )
            }
            .alert("删除完成", isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )) {
                Button("好的", role: .cancel) { alertMessage = nil }
            } message: {
                Text(alertMessage ?? "")
            }
        }
    }

    private var safetyBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.shield.fill")
                .font(.body)
                .foregroundColor(PPTheme.accentBlue)
                .accessibilityHidden(true)
            Text("点照片可放大检查，点“恢复”立刻留下来。点下方确认删除后会移入手机系统“最近删除”（30 天内仍可找回）。")
                .font(.caption)
                .foregroundColor(PPTheme.textSecondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frostedGlassCard(cornerRadius: 16)
    }

    private var bottomCommitBar: some View {
        Button {
            Task { await executeSystemBatchTrash() }
        } label: {
            HStack(spacing: 8) {
                if isCommittingDelete {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: "trash.fill")
                        .font(.subheadline.weight(.semibold))
                }
                Text("确认删除（\(ledger.stagedTrash.count) 张 · \(ByteFormatterUtil.format(bytes: ledger.stagedTotalBytes))）")
                    .font(.body.weight(.semibold))
                    .numericRollTransition()
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(PPTheme.deleteRed, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: PPTheme.deleteRed.opacity(0.28), radius: 14, y: 6)
        }
        .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 16))
        .disabled(isCommittingDelete)
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        .accessibilityIdentifier("trash_commit_delete_btn")
        .accessibilityHint("调用 iOS 系统相册确认框，将待删清单中的照片移入系统最近删除")
    }

    private var emptyVaultView: some View {
        VStack(spacing: 14) {
            Spacer()
            ZStack {
                Circle()
                    .fill(Color.primary.opacity(0.06))
                    .frame(width: 76, height: 76)
                Image(systemName: "trash")
                    .font(.largeTitle)
                    .foregroundColor(PPTheme.textSecondary)
            }
            .accessibilityHidden(true)

            Text("暂无待删照片")
                .font(.title3.weight(.bold))
                .foregroundColor(PPTheme.textPrimary)

            Text("挑照片时左滑不要的照片会先集中在这里，让你检查一遍后再统一删除，不怕手滑误删。")
                .font(.subheadline)
                .foregroundColor(PPTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)

            ScreenshotQuickCleanCard(
                library: library,
                ledger: ledger,
                showWhenEmpty: false
            )
            .padding(.horizontal, 20)
            .padding(.top, 8)

            Spacer()
        }
    }

    private func executeSystemBatchTrash() async {
        let stagedSnapshot = ledger.stagedTrashSorted
        let targetIDs = stagedSnapshot.map(\.assetID)
        guard !targetIDs.isEmpty else { return }
        let bytesSnapshot = Dictionary(uniqueKeysWithValues: stagedSnapshot.map { ($0.assetID, $0.estimatedBytes) })
        let totalPreviewBytes = stagedSnapshot.reduce(Int64(0)) { $0 + $1.estimatedBytes }

        isCommittingDelete = true
        defer { isCommittingDelete = false }

        do {
            let freedPreview = ByteFormatterUtil.format(bytes: totalPreviewBytes)
            let deletedIDs = try await library.commitStagedDeletionToSystemTrash(assetIDs: targetIDs)
            if !deletedIDs.isEmpty {
                withAnimation(PPTheme.springSmooth) {
                    ledger.confirmSystemDeletionSucceeded(for: deletedIDs, fallbackBytesByID: bytesSnapshot)
                }
                await library.reloadLibraryIndex()
                HapticEngine.shared.sprintMilestoneReached()
                alertMessage = "已将 \(deletedIDs.count) 张照片移入手机“最近删除”，腾出约 \(freedPreview) 空间。"
            }
        } catch {
            // 用户取消系统弹窗时保留待删清单不丢失
        }
    }
}

private struct StagedTrashGridCell: View {
    let entry: StagedTrashEntry
    @ObservedObject var library: PhotoLibraryService
    let onInspect: () -> Void
    let onRescue: () -> Void

    var body: some View {
        let formattedSize = ByteFormatterUtil.format(bytes: entry.estimatedBytes)
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Button(action: onInspect) {
                    AsyncThumbnailSquare(assetID: entry.assetID, library: library, size: geo.size.width)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("待删照片，大小 \(formattedSize)，点按放大查看")

                HStack(spacing: 4) {
                    Text(formattedSize)
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 2)
                    Button(action: onRescue) {
                        Text("恢复")
                            .font(.caption2.weight(.bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(PPTheme.accentBlue, in: Capsule())
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 12))
                    .frame(minWidth: 44, minHeight: 36, alignment: .trailing)
                    .accessibilityLabel("恢复这张 \(formattedSize) 的照片")
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .background(
                    LinearGradient(
                        colors: [Color.clear, Color.black.opacity(0.75)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

private struct StagedItemPreviewSheet: View {
    let entry: StagedTrashEntry
    @ObservedObject var library: PhotoLibraryService
    let onRescue: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1.0
    @State private var offset: CGSize = .zero

    var body: some View {
        NavigationStack {
            ZStack {
                NordicCanvasBackground()

                VStack(spacing: 16) {
                    SyncZoomImageView(
                        assetID: entry.assetID,
                        library: library,
                        scale: $scale,
                        normalizedOffset: $offset
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                    )
                    .padding(.horizontal, 14)

                    Text("\(entry.sourceTag)  ·  大小 \(ByteFormatterUtil.format(bytes: entry.estimatedBytes))")
                        .font(.footnote)
                        .foregroundColor(PPTheme.textSecondary)

                    Button(action: onRescue) {
                        Label("恢复并保留这张照片", systemImage: "arrow.uturn.backward")
                            .font(.body.weight(.semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(PPTheme.accentBlue, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 16))
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                }
            }
            .navigationTitle("大图检查")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { dismiss() }
                        .font(.body.weight(.semibold))
                        .foregroundColor(PPTheme.accentBlue)
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
        }
    }
}
