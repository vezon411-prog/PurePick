import SwiftUI

/// 暂存保险箱：所有淘汰照片在此二次过目核验，支持单张放大检视与一键救回，确认后仅弹一次系统删除框
struct TrashVaultView: View {
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var ledger: DecisionLedgerStore

    @State private var inspectingEntry: StagedTrashEntry?
    @State private var isCommittingDelete: Bool = false
    @State private var alertMessage: String?

    private let gridColumns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                Color(red: 0.04, green: 0.05, blue: 0.08).ignoresSafeArea()

                if ledger.stagedTrash.isEmpty {
                    emptyVaultView
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            safetyBanner

                            LazyVGrid(columns: gridColumns, spacing: 8) {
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
                        .padding(.horizontal, 14)
                        .padding(.top, 10)
                        .padding(.bottom, 110)
                    }

                    bottomCommitBar
                }
            }
            .navigationTitle("暂存保险箱")
            .toolbar {
                if !ledger.stagedTrash.isEmpty {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("全部救回") {
                            let allIDs = Array(ledger.stagedTrash.keys)
                            for id in allIDs {
                                ledger.rescueFromTrash(id, markAsKept: false)
                            }
                            HapticEngine.shared.undoTriggered()
                        }
                        .font(.subheadline)
                        .foregroundColor(Color(red: 0.18, green: 0.90, blue: 0.62))
                    }
                }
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
            .alert("系统清理反馈", isPresented: Binding(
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
                .foregroundColor(Color(red: 0.18, green: 0.90, blue: 0.62))
            Text("点按缩略图可看大图，点“救回”即刻恢复为保留。提交后照片将移入 iPhone 系统“最近删除”保留 30 天。")
                .font(.caption2)
                .foregroundColor(.white.opacity(0.75))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var bottomCommitBar: some View {
        VStack(spacing: 0) {
            Divider().background(Color.white.opacity(0.1))
            Button {
                Task { await executeSystemBatchTrash() }
            } label: {
                HStack {
                    if isCommittingDelete {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "trash.fill")
                    }
                    Text("确认移入系统最近删除（\(ledger.stagedTrash.count) 张 · \(ByteFormatterUtil.format(bytes: ledger.stagedTotalBytes))）")
                        .font(.subheadline.weight(.bold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(Color(red: 0.92, green: 0.26, blue: 0.36), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .disabled(isCommittingDelete)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(.ultraThinMaterial)
    }

    private var emptyVaultView: some View {
        VStack(spacing: 14) {
            Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                .font(.system(size: 48))
                .foregroundColor(.white.opacity(0.3))
            Text("暂存保险箱为空")
                .font(.headline)
                .foregroundColor(.white)
            Text("你在逐帧刷或同刻擂台中淘汰的照片会暂存在这里，方便你随时反悔救回。")
                .font(.caption)
                .foregroundColor(.white.opacity(0.6))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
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
                alertMessage = "已成功将 \(deletedIDs.count) 张照片移入系统“最近删除”，预计腾出 \(freedPreview) 空间（如需立即释放物理闪存，可在系统相册“最近删除”中清空）。"
            }
        } catch {
            // 用户在系统弹窗点击了“取消”时，保留暂存队列原封不动，绝不误清账本
        }
    }
}

private struct StagedTrashGridCell: View {
    let entry: StagedTrashEntry
    @ObservedObject var library: PhotoLibraryService
    let onInspect: () -> Void
    let onRescue: () -> Void

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                AsyncThumbnailSquare(assetID: entry.assetID, library: library, size: geo.size.width)
                    .onTapGesture {
                        onInspect()
                    }

                HStack {
                    Text(ByteFormatterUtil.format(bytes: entry.estimatedBytes))
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white)
                    Spacer()
                    Button(action: onRescue) {
                        Text("救回")
                            .font(.system(size: 10, weight: .heavy))
                            .foregroundColor(.black)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color(red: 0.18, green: 0.90, blue: 0.62), in: Capsule())
                    }
                }
                .padding(6)
                .background(
                    LinearGradient(
                        colors: [.clear, .black.opacity(0.78)],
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
            VStack(spacing: 16) {
                SyncZoomImageView(
                    assetID: entry.assetID,
                    library: library,
                    scale: $scale,
                    normalizedOffset: $offset
                )
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.horizontal, 14)

                Text("来源：\(entry.sourceTag) · 占用 \(ByteFormatterUtil.format(bytes: entry.estimatedBytes))")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.7))

                Button(action: onRescue) {
                    Label("救回此照片（标记为保留）", systemImage: "arrow.uturn.backward.circle.fill")
                        .font(.headline)
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(Color(red: 0.18, green: 0.90, blue: 0.62), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
            .background(Color(red: 0.05, green: 0.06, blue: 0.09).ignoresSafeArea())
            .navigationTitle("淘汰前细节复核")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
