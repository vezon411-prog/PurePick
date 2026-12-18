import SwiftUI
import UserNotifications

/// 犹豫冰盒（清冷雾面玻璃风：沉淀纠结照片，支持按需开启到期本地通知提醒）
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
            .navigationTitle("犹豫冰盒")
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
                Image(systemName: "snowflake")
                    .font(.body.weight(.medium))
                    .foregroundColor(PPTheme.frostBlue)
                    .accessibilityHidden(true)
                Text("已到时可复审 \(unlockedCount) 张  ·  共暂存 \(totalCount) 张")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(PPTheme.textPrimary)
            }

            Text("拿不定主意的照片下滑暂存于此，沉淀 \(Int(permissions.iceboxCooldownHours)) 小时跳出当下纠结后，去留一目了然。")
                .font(.caption)
                .foregroundColor(PPTheme.textSecondary)

            if !permissions.isIceboxReminderEnabled && permissions.notificationStatus != .denied {
                Button {
                    Task {
                        _ = await permissions.setIceboxReminder(
                            enabled: true,
                            nextUnlockDate: ledger.earliestPendingIceboxUnlockDate
                        )
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "bell.badge")
                            .font(.caption)
                        Text("开启冷却到期本地提醒")
                            .font(.caption.weight(.medium))
                    }
                    .foregroundColor(PPTheme.frostBlue)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                    .background(PPTheme.frostBlue.opacity(0.12), in: Capsule())
                    .overlay(Capsule().strokeBorder(PPTheme.frostBlue.opacity(0.26), lineWidth: 0.6))
                }
                .frame(minHeight: 44, alignment: .leading)
                .accessibilityHint("开启后，当冰盒内的照片完成沉淀时发送一条本地通知提醒您")
            }

            HStack(spacing: 10) {
                if unlockedCount > 0 {
                    Button {
                        let ids = ledger.unlockedIceboxEntries().map(\.assetID)
                        reviewScope = .iceboxReview(ids)
                    } label: {
                        Text("审阅已到时照片 (\(unlockedCount))")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(Color(red: 0.05, green: 0.07, blue: 0.10))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(PPTheme.iceSilver, in: Capsule())
                    }
                }

                Button {
                    let allIDs = ledger.iceboxSorted.map(\.assetID)
                    reviewScope = .iceboxReview(allIDs)
                } label: {
                    Text("全部立即复审")
                        .font(.caption.weight(.medium))
                        .foregroundColor(PPTheme.textPrimary)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(Color.white.opacity(0.08), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.6))
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frostedGlassCard(cornerRadius: 22, rimOpacity: 0.22)
    }

    private var emptyIceboxView: some View {
        VStack(spacing: 14) {
            Image(systemName: "snowflake")
                .font(.largeTitle.weight(.light))
                .foregroundColor(PPTheme.frostBlue.opacity(0.65))
                .accessibilityHidden(true)
            Text("冰盒暂无照片")
                .font(.headline)
                .foregroundColor(PPTheme.textPrimary)
            Text("审阅照片遇到纠结瞬间时向下滑动，即可暂存冰盒沉淀 \(Int(permissions.iceboxCooldownHours)) 小时。")
                .font(.caption)
                .foregroundColor(PPTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 42)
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
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundColor(unlocked ? Color(red: 0.05, green: 0.07, blue: 0.10) : PPTheme.textPrimary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            unlocked
                                ? PPTheme.iceSilver
                                : Color(red: 0.04, green: 0.06, blue: 0.09).opacity(0.84)
                        )
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .aspectRatio(1, contentMode: .fit)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("冰盒照片，状态：\(statusLabel)，点按立即复审")
    }
}
