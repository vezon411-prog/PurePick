import SwiftUI

/// 暂存箱（清冷雾面玻璃风：网格清爽直观，随时一键救回，单次确认移入系统最近删除）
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
                } else {
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 16) {
                            safetyBanner

                            LazyVGrid(columns: gridColumns, spacing: 10) {
                                ForEach(ledger.stagedTrashSorted) { entry in
                                    StagedTrashGridCell(
                                        entry: entry,
                                        library: library,
                                        onInspect: { inspectingEntry = entry },
                                        onRescue: {
                                            HapticEngine.shared.keepConfirmed()
                                            ledger.rescueFromTrash(entry.assetID, markAsKept: true)
                                        }
                                    )
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                        .padding(.bottom, 115)
                    }

                    bottomCommitBar
                }
            }
            .navigationTitle("暂存箱")
            .toolbar {
                if !ledger.stagedTrash.isEmpty {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("全部恢复") {
                            showRescueAllConfirm = true
                        }
                        .font(.subheadline)
                        .foregroundColor(PPTheme.iceSilver)
                        .frame(minWidth: 44, minHeight: 44)
                    }
                }
            }
            .confirmationDialog(
                "处理暂存箱中的 \(ledger.stagedTrash.count) 张照片",
                isPresented: $showRescueAllConfirm,
                titleVisibility: .visible
            ) {
                Button("全部恢复并标记为保留") {
                    HapticEngine.shared.keepConfirmed()
                    ledger.rescueAllFromTrash(markAsKept: true)
                }
                Button("全部退回待审列表（重新审阅）") {
                    HapticEngine.shared.undoTriggered()
                    ledger.rescueAllFromTrash(markAsKept: false)
                }
                Button("取消", role: .cancel) {}
            }
            .sheet(item: $inspectingEntry) { entry in
                StagedItemPreviewSheet(
                    entry: entry,
                    library: library,
                    onRescue: {
                        ledger.rescueFromTrash(entry.assetID, markAsKept: true)
                        inspectingEntry = nil
                    }
                )
            }
            .alert("清理完成", isPresented: Binding(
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
            Image(systemName: "shield.lefthalf.filled")
                .foregroundColor(PPTheme.frostBlue)
                .accessibilityHidden(true)
            Text("点按照片可放大复核，点“恢复”即刻留存。确认清理后将移入 iPhone 系统“最近删除”（仍保留 30 天）。")
                .font(.caption2)
                .foregroundColor(PPTheme.textSecondary)
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frostedGlassCard(cornerRadius: 16, rimOpacity: 0.18)
    }

    private var bottomCommitBar: some View {
        Button {
            Task { await executeSystemBatchTrash() }
        } label: {
            HStack(spacing: 8) {
                if isCommittingDelete {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: "trash")
                        .font(.subheadline.weight(.semibold))
                }
                Text("确认移入最近删除（\(ledger.stagedTrash.count) 张 · \(ByteFormatterUtil.format(bytes: ledger.stagedTotalBytes))）")
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(PPTheme.trashRose.opacity(0.88), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.6)
            )
            .shadow(color: Color.black.opacity(0.35), radius: 14, y: 6)
        }
        .disabled(isCommittingDelete)
        .padding(.horizontal, 16)
        .padding(.bottom, 14)
        .accessibilityIdentifier("trash_commit_delete_btn")
        .accessibilityHint("调用 iOS 系统相册授权弹窗，将暂存箱照片统一移入系统最近删除")
    }

    private var emptyVaultView: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "archivebox")
                .font(.largeTitle.weight(.light))
                .foregroundColor(PPTheme.textMuted)
                .accessibilityHidden(true)
            Text("暂存箱为空")
                .font(.headline)
                .foregroundColor(PPTheme.textPrimary)
            Text("审阅时左滑或对比淘汰的照片会先暂存在这里，核对无误后再统一清理。")
                .font(.caption)
                .foregroundColor(PPTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 42)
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
                ledger.confirmSystemDeletionSucceeded(for: deletedIDs, fallbackBytesByID: bytesSnapshot)
                await library.reloadLibraryIndex()
                HapticEngine.shared.sprintMilestoneReached()
                alertMessage = "已将 \(deletedIDs.count) 张照片移入系统“最近删除”，预计腾出 \(freedPreview) 空间。"
            }
        } catch {
            // 用户取消系统弹窗时保留暂存项不丢失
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
                .accessibilityLabel("暂存待删照片，大小 \(formattedSize)，点按放大复核")

                HStack(spacing: 4) {
                    Text(formattedSize)
                        .font(.caption2.weight(.medium).monospacedDigit())
                        .foregroundColor(PPTheme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 2)
                    Button(action: onRescue) {
                        Text("恢复")
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(Color(red: 0.05, green: 0.07, blue: 0.10))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(PPTheme.iceSilver, in: Capsule())
                    }
                    .frame(minWidth: 44, minHeight: 36, alignment: .trailing)
                    .contentShape(Rectangle())
                    .accessibilityLabel("恢复这张 \(formattedSize) 的照片并标记保留")
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .background(
                    LinearGradient(
                        colors: [
                            Color.black.opacity(0.0),
                            Color(red: 0.03, green: 0.05, blue: 0.08).opacity(0.86)
                        ],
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
                            .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.6)
                    )
                    .padding(.horizontal, 14)

                    Text("\(entry.sourceTag)  ·  占用 \(ByteFormatterUtil.format(bytes: entry.estimatedBytes))")
                        .font(.caption)
                        .foregroundColor(PPTheme.textSecondary)

                    Button(action: onRescue) {
                        Label("恢复并保留此照片", systemImage: "arrow.uturn.backward")
                            .font(.headline)
                            .foregroundColor(Color(red: 0.05, green: 0.07, blue: 0.10))
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(PPTheme.iceSilver, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                }
            }
            .navigationTitle("大图复核")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundColor(PPTheme.iceSilver)
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
        }
    }
}
