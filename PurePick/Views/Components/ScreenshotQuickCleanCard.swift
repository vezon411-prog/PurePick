import SwiftUI

/// 系统截图一键删除卡片（首页 & 待删清单通用：一键直删全部系统截图，自动保护已收藏截图，也可选择先放入待删清单预览）
struct ScreenshotQuickCleanCard: View {
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var ledger: DecisionLedgerStore
    var showWhenEmpty: Bool = true
    var onJumpToTrash: (() -> Void)? = nil

    @State private var showActionDialog: Bool = false
    @State private var isExecuting: Bool = false
    @State private var resultAlertMessage: String? = nil

    private var allScreenshots: [AssetStub] {
        library.allStubs.filter { $0.mediaKind == .screenshot }
    }

    private var cleanableScreenshots: [AssetStub] {
        allScreenshots.filter { !$0.isFavorite }
    }

    private var unreviewedCleanableScreenshots: [AssetStub] {
        cleanableScreenshots.filter { ledger.isUnreviewed($0.id) }
    }

    private var unstagedCleanableScreenshots: [AssetStub] {
        cleanableScreenshots.filter { ledger.stagedTrash[$0.id] == nil }
    }

    private var favoritedCount: Int {
        max(0, allScreenshots.count - cleanableScreenshots.count)
    }

    var body: some View {
        let count = cleanableScreenshots.count
        let estBytes = PhotoLibraryService.fastEstimatedBytes(for: cleanableScreenshots)

        if count > 0 || showWhenEmpty {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            count > 0
                                ? PPTheme.deleteRed.opacity(0.12)
                                : Color.primary.opacity(0.06)
                        )
                        .frame(width: 46, height: 46)
                    Image(systemName: "rectangle.dashed")
                        .font(.title3.weight(.semibold))
                        .foregroundColor(count > 0 ? PPTheme.deleteRed : PPTheme.textMuted)
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text("系统截图一键删除")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(PPTheme.textPrimary)

                    if count > 0 {
                        Text("检测到 \(count) 张截图（约 \(ByteFormatterUtil.format(bytes: estBytes))）\(favoritedCount > 0 ? " · 跳过 \(favoritedCount) 张收藏" : "")")
                            .font(.caption)
                            .foregroundColor(PPTheme.textSecondary)
                            .lineLimit(2)
                    } else {
                        Text(favoritedCount > 0 ? "无待清理截图（已保护 \(favoritedCount) 张收藏截图）" : "当前相册没有可清理的系统截图")
                            .font(.caption)
                            .foregroundColor(PPTheme.textSecondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 6)

                Button {
                    HapticEngine.shared.thresholdTick()
                    showActionDialog = true
                } label: {
                    HStack(spacing: 4) {
                        if isExecuting {
                            ProgressView()
                                .tint(.white)
                                .scaleEffect(0.85)
                        } else {
                            Image(systemName: "trash.fill")
                                .font(.caption.weight(.bold))
                        }
                        Text("一键删除")
                            .font(.caption.weight(.bold))
                    }
                    .foregroundColor(count > 0 ? .white : PPTheme.textMuted)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .background(
                        count > 0 ? PPTheme.deleteRed : Color.primary.opacity(0.07),
                        in: Capsule()
                    )
                }
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 18))
                .frame(minWidth: 44, minHeight: 44)
                .disabled(count == 0 || isExecuting)
                .accessibilityIdentifier("screenshot_quick_delete_btn")
                .accessibilityLabel("系统截图一键删除，共 \(count) 张")
            }
            .padding(16)
            .frostedGlassCard(cornerRadius: 20)
            .modifier(
                ScreenshotCleanDialogModifier(
                    isPresented: $showActionDialog,
                    isExecuting: $isExecuting,
                    resultAlertMessage: $resultAlertMessage,
                    cleanableScreenshots: cleanableScreenshots,
                    unreviewedScreenshots: unreviewedCleanableScreenshots,
                    unstagedScreenshots: unstagedCleanableScreenshots,
                    favoritedCount: favoritedCount,
                    library: library,
                    ledger: ledger,
                    onJumpToTrash: onJumpToTrash
                )
            )
        }
    }
}

/// 顶部玻璃状态栏内嵌的紧凑“一键删截图”胶囊按钮（在“手机截图”分类与浏览截图时直接可用）
struct ScreenshotQuickCleanPillButton: View {
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var ledger: DecisionLedgerStore
    var onJumpToTrash: (() -> Void)? = nil

    @State private var showActionDialog: Bool = false
    @State private var isExecuting: Bool = false
    @State private var resultAlertMessage: String? = nil

    private var allScreenshots: [AssetStub] {
        library.allStubs.filter { $0.mediaKind == .screenshot }
    }

    private var cleanableScreenshots: [AssetStub] {
        allScreenshots.filter { !$0.isFavorite }
    }

    private var unreviewedCleanableScreenshots: [AssetStub] {
        cleanableScreenshots.filter { ledger.isUnreviewed($0.id) }
    }

    private var unstagedCleanableScreenshots: [AssetStub] {
        cleanableScreenshots.filter { ledger.stagedTrash[$0.id] == nil }
    }

    private var favoritedCount: Int {
        max(0, allScreenshots.count - cleanableScreenshots.count)
    }

    var body: some View {
        let count = cleanableScreenshots.count
        if count > 0 {
            Button {
                HapticEngine.shared.thresholdTick()
                showActionDialog = true
            } label: {
                HStack(spacing: 4) {
                    if isExecuting {
                        ProgressView()
                            .tint(PPTheme.deleteRed)
                            .scaleEffect(0.8)
                    } else {
                        Image(systemName: "trash.fill")
                            .font(.caption.weight(.semibold))
                    }
                    Text("一键删截图(\(count))")
                        .font(.caption.weight(.bold))
                        .numericRollTransition()
                }
                .foregroundColor(PPTheme.deleteRed)
                .padding(.horizontal, 11)
                .frame(minHeight: 34)
                .background(PPTheme.deleteRed.opacity(0.12), in: Capsule())
            }
            .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 17))
            .frame(minWidth: 44, minHeight: 44)
            .disabled(isExecuting)
            .accessibilityIdentifier("deck_screenshot_quick_delete_btn")
            .accessibilityLabel("一键删除全部 \(count) 张系统截图")
            .modifier(
                ScreenshotCleanDialogModifier(
                    isPresented: $showActionDialog,
                    isExecuting: $isExecuting,
                    resultAlertMessage: $resultAlertMessage,
                    cleanableScreenshots: cleanableScreenshots,
                    unreviewedScreenshots: unreviewedCleanableScreenshots,
                    unstagedScreenshots: unstagedCleanableScreenshots,
                    favoritedCount: favoritedCount,
                    library: library,
                    ledger: ledger,
                    onJumpToTrash: onJumpToTrash
                )
            )
        }
    }
}

private struct ScreenshotCleanDialogModifier: ViewModifier {
    @Binding var isPresented: Bool
    @Binding var isExecuting: Bool
    @Binding var resultAlertMessage: String?

    let cleanableScreenshots: [AssetStub]
    let unreviewedScreenshots: [AssetStub]
    let unstagedScreenshots: [AssetStub]
    let favoritedCount: Int
    let library: PhotoLibraryService
    let ledger: DecisionLedgerStore
    let onJumpToTrash: (() -> Void)?

    func body(content: Content) -> some View {
        content
            .confirmationDialog(
                "系统截图一键删除（共 \(cleanableScreenshots.count) 张）",
                isPresented: $isPresented,
                titleVisibility: .visible
            ) {
                Button("直接删除全部系统截图（\(cleanableScreenshots.count) 张）", role: .destructive) {
                    Task { await executeDirectSystemDelete(targetStubs: cleanableScreenshots) }
                }

                if unreviewedScreenshots.count > 0 && unreviewedScreenshots.count < cleanableScreenshots.count {
                    Button("仅删除未整理的系统截图（\(unreviewedScreenshots.count) 张，保留已挑过的）", role: .destructive) {
                        Task { await executeDirectSystemDelete(targetStubs: unreviewedScreenshots) }
                    }
                }

                if !unstagedScreenshots.isEmpty {
                    Button("先放入“待删清单”核对后再删（\(unstagedScreenshots.count) 张）") {
                        Task { await executeBatchStageToTrash(targetStubs: unstagedScreenshots) }
                    }
                }

                Button("取消", role: .cancel) {}
            } message: {
                Text("直接删除会唤起 iOS 系统确认框，将系统截图移入手机“最近删除”（30 天内仍可找回）\(favoritedCount > 0 ? "；已自动保护 \(favoritedCount) 张收藏截图" : "")。")
            }
            .alert("截图清理完成", isPresented: Binding(
                get: { resultAlertMessage != nil },
                set: { if !$0 { resultAlertMessage = nil } }
            )) {
                Button("好的", role: .cancel) { resultAlertMessage = nil }
            } message: {
                Text(resultAlertMessage ?? "")
            }
    }

    @MainActor
    private func executeDirectSystemDelete(targetStubs: [AssetStub]) async {
        let ids = targetStubs.map(\.id)
        guard !ids.isEmpty, !isExecuting else { return }

        isExecuting = true
        defer { isExecuting = false }

        let exactBytesByID = await library.computeExactBytesByID(for: ids)
        do {
            let deletedIDs = try await library.commitStagedDeletionToSystemTrash(assetIDs: ids)
            if !deletedIDs.isEmpty {
                let freedBytes = deletedIDs.reduce(Int64(0)) { $0 + (exactBytesByID[$1] ?? 0) }
                withAnimation(PPTheme.springSmooth) {
                    ledger.confirmSystemDeletionSucceeded(for: deletedIDs, fallbackBytesByID: exactBytesByID)
                }
                await library.reloadLibraryIndex()
                HapticEngine.shared.keepConfirmed()
                resultAlertMessage = "已将 \(deletedIDs.count) 张系统截图移入手机“最近删除”，腾出约 \(ByteFormatterUtil.format(bytes: freedBytes)) 空间。"
            }
        } catch {
            // 用户在 iOS 系统确认弹窗点击了“不删除”，不改动任何照片
        }
    }

    @MainActor
    private func executeBatchStageToTrash(targetStubs: [AssetStub]) async {
        let ids = targetStubs.map(\.id)
        guard !ids.isEmpty, !isExecuting else { return }

        isExecuting = true
        defer { isExecuting = false }

        let exactBytesByID = await library.computeExactBytesByID(for: ids)
        withAnimation(PPTheme.springSmooth) {
            ledger.stageBatchForTrash(
                orderedIDs: ids,
                bytesByID: exactBytesByID,
                sourceTag: "系统截图一键移入"
            )
        }
        HapticEngine.shared.trashStaged()
        if let onJumpToTrash {
            onJumpToTrash()
        } else {
            resultAlertMessage = "已将 \(ids.count) 张系统截图放入“待删清单”，核对后点击确认即可统一删除。"
        }
    }
}
