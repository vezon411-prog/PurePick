import SwiftUI
import UserNotifications

/// 待定照片区（原“犹豫冰盒”改为直白易懂的“待定”：纠结的照片先放这里，过一天再看）
struct IceboxView: View {
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var ledger: DecisionLedgerStore
    @ObservedObject var permissions: DevicePermissionManager

    @State private var reviewScope: SessionScope?

    private let gridColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                NordicCanvasBackground()

                if ledger.icebox.isEmpty {
                    emptyIceboxView
                        .transition(.opacity)
                } else {
                    let now = Date()
                    let unlocked = ledger.unlockedIceboxEntries(at: now)
                    let allEntries = ledger.iceboxSorted

                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 18) {
                            iceboxHeaderCard(unlockedCount: unlocked.count, totalCount: allEntries.count)

                            LazyVGrid(columns: gridColumns, spacing: 10) {
                                ForEach(allEntries) { entry in
                                    IceboxGridCell(
                                        entry: entry,
                                        now: now,
                                        library: library,
                                        onReviewSingle: {
                                            HapticEngine.shared.thresholdTick()
                                            reviewScope = .iceboxReview([entry.assetID])
                                        }
                                    )
                                }
                            }
                        }
                        .padding(16)
                    }
                }
            }
            .animation(PPTheme.springSmooth, value: ledger.icebox.count)
            .navigationTitle("待定照片")
            .navigationBarTitleDisplayMode(.large)
            .fullScreenCover(item: $reviewScope) { scope in
                NavigationStack {
                    SwipeDeckContainerView(
                        scope: scope,
                        library: library,
                        ledger: ledger,
                        permissions: permissions,
                        isEmbeddedInTab: false,
                        onJumpToTrash: { reviewScope = nil }
                    )
                }
            }
        }
    }

    private func iceboxHeaderCard(unlockedCount: Int, totalCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "clock.fill")
                    .font(.body)
                    .foregroundColor(PPTheme.pendingIndigo)
                    .accessibilityHidden(true)
                Text("已到时间 \(unlockedCount) 张  ·  共暂放 \(totalCount) 张")
                    .font(.headline)
                    .foregroundColor(PPTheme.textPrimary)
                    .numericRollTransition()
            }

            Text("挑照片时拿不定主意，向下滑就能先放到这里，过 \(Int(permissions.iceboxCooldownHours)) 小时再回头看更容易决定留还是删。")
                .font(.footnote)
                .foregroundColor(PPTheme.textSecondary)

            if !permissions.isIceboxReminderEnabled && permissions.notificationStatus != .denied {
                Button {
                    HapticEngine.shared.thresholdTick()
                    Task {
                        _ = await permissions.setIceboxReminder(
                            enabled: true,
                            nextUnlockDate: ledger.earliestPendingIceboxUnlockDate
                        )
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "bell.badge.fill")
                            .font(.caption)
                        Text("开启到期提醒通知")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundColor(PPTheme.accentBlue)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .background(PPTheme.accentBlue.opacity(0.12), in: Capsule())
                }
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 18))
                .frame(minHeight: 44, alignment: .leading)
            }

            HStack(spacing: 10) {
                if unlockedCount > 0 {
                    Button {
                        HapticEngine.shared.thresholdTick()
                        let ids = ledger.unlockedIceboxEntries().map(\.assetID)
                        reviewScope = .iceboxReview(ids)
                    } label: {
                        Text("重选已到时间的 (\(unlockedCount))")
                            .font(.footnote.weight(.semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 42)
                            .background(PPTheme.accentBlue, in: Capsule())
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 21))
                }

                Button {
                    HapticEngine.shared.thresholdTick()
                    let allIDs = ledger.iceboxSorted.map(\.assetID)
                    reviewScope = .iceboxReview(allIDs)
                } label: {
                    Text("全部现在重选")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(PPTheme.accentBlue)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 42)
                        .background(PPTheme.accentBlue.opacity(0.12), in: Capsule())
                }
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 21))
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frostedGlassCard(cornerRadius: 20)
    }

    private var emptyIceboxView: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(PPTheme.pendingIndigo.opacity(0.12))
                    .frame(width: 76, height: 76)
                Image(systemName: "clock")
                    .font(.largeTitle)
                    .foregroundColor(PPTheme.pendingIndigo)
            }
            .accessibilityHidden(true)

            Text("暂无待定照片")
                .font(.title3.weight(.bold))
                .foregroundColor(PPTheme.textPrimary)

            Text("挑照片时遇到纠结舍不得立刻删的照片，向下滑即可先放进这里，过 \(Int(permissions.iceboxCooldownHours)) 小时再决定。")
                .font(.subheadline)
                .foregroundColor(PPTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
    }
}

private struct IceboxGridCell: View {
    let entry: IceboxEntry
    let now: Date
    @ObservedObject var library: PhotoLibraryService
    let onReviewSingle: () -> Void

    var body: some View {
        let unlocked = entry.isUnlocked(at: now)
        let statusLabel = entry.remainingText(at: now)

        Button(action: onReviewSingle) {
            GeometryReader { geo in
                ZStack(alignment: .bottom) {
                    AsyncThumbnailSquare(assetID: entry.assetID, library: library, size: geo.size.width)

                    Text(statusLabel)
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            unlocked
                                ? PPTheme.accentBlue.opacity(0.92)
                                : Color.black.opacity(0.62)
                        )
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .aspectRatio(1, contentMode: .fit)
        }
        .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 12))
        .accessibilityLabel("待定照片，\(statusLabel)，点按重新挑选")
    }
}
