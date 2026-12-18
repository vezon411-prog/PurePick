import SwiftUI
import Photos
import UIKit

enum MainTab: Hashable {
    case dashboard
    case quickSwipe
    case icebox
    case trashVault
}

struct RootTabView: View {
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var ledger: DecisionLedgerStore

    @State private var selectedTab: MainTab = .dashboard

    init(library: PhotoLibraryService, ledger: DecisionLedgerStore) {
        self.library = library
        self.ledger = ledger

        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithTransparentBackground()
        tabAppearance.backgroundEffect = UIBlurEffect(style: .systemUltraThinMaterialDark)
        tabAppearance.backgroundColor = UIColor(red: 0.05, green: 0.07, blue: 0.10, alpha: 0.72)
        UITabBar.appearance().standardAppearance = tabAppearance
        UITabBar.appearance().scrollEdgeAppearance = tabAppearance
    }

    var body: some View {
        Group {
            if library.hasReadAccess {
                authorizedTabContainer
            } else {
                PermissionOnboardingView(library: library)
            }
        }
    }

    private var authorizedTabContainer: some View {
        TabView(selection: $selectedTab) {
            HomeDashboardView(library: library, ledger: ledger, selectedTab: $selectedTab)
                .tabItem {
                    Label("总览", systemImage: "square.grid.2x2")
                }
                .tag(MainTab.dashboard)

            NavigationStack {
                SwipeDeckContainerView(
                    scope: .lens(.allUnreviewed),
                    library: library,
                    ledger: ledger,
                    isEmbeddedInTab: true,
                    onJumpToTrash: { selectedTab = .trashVault }
                )
            }
            .tabItem {
                Label("逐帧审", systemImage: "square.on.square")
            }
            .tag(MainTab.quickSwipe)

            IceboxView(library: library, ledger: ledger)
                .tabItem {
                    Label("冰盒", systemImage: "snowflake")
                }
                .badge(ledger.unlockedIceboxEntries().count)
                .tag(MainTab.icebox)

            TrashVaultView(library: library, ledger: ledger)
                .tabItem {
                    Label("暂存箱", systemImage: "archivebox")
                }
                .badge(ledger.stagedTrash.count)
                .tag(MainTab.trashVault)
        }
        .tint(PPTheme.iceSilver)
    }
}

/// 首次启动隐私与理念授权页（清冷雾面玻璃风）
private struct PermissionOnboardingView: View {
    @ObservedObject var library: PhotoLibraryService

    var body: some View {
        ZStack {
            NordicCanvasBackground()

            VStack(spacing: 28) {
                Spacer()

                ZStack {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(PPTheme.frostBlue.opacity(0.08))
                        .frame(width: 96, height: 96)
                        .frostedGlassCard(cornerRadius: 28, rimOpacity: 0.28)

                    Image(systemName: "camera.aperture")
                        .font(.system(size: 40, weight: .light))
                        .foregroundStyle(PPTheme.iceSilver)
                }

                VStack(spacing: 10) {
                    Text("留帧 PurePick")
                        .font(.system(size: 28, weight: .semibold))
                        .tracking(1.2)
                        .foregroundColor(PPTheme.textPrimary)

                    Text("不盲目归类群删 · 每一张去留皆由你亲眼定夺")
                        .font(.subheadline)
                        .foregroundColor(PPTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }

                VStack(alignment: .leading, spacing: 18) {
                    FeaturePledgeRow(
                        icon: "hand.tap",
                        title: "自主去留 · 双图联动验焦",
                        detail: "连拍照片支持上下同屏同步放大对比，不替你预勾选删除任何一张照片。"
                    )
                    FeaturePledgeRow(
                        icon: "snowflake",
                        title: "24 小时犹豫冰盒",
                        detail: "拿不定主意的照片下滑暂存冰盒，不卡顿心流，沉淀一天后再做决定。"
                    )
                    FeaturePledgeRow(
                        icon: "lock.shield",
                        title: "纯本地离线 · 双重防误删",
                        detail: "零联网上传；待删照片先入暂存箱核对，确认清理后仍可在系统最近删除保留 30 天。"
                    )
                }
                .padding(22)
                .frostedGlassCard(cornerRadius: 24, rimOpacity: 0.22)
                .padding(.horizontal, 22)

                Spacer()

                if library.authorizationStatus == .denied || library.authorizationStatus == .restricted {
                    VStack(spacing: 12) {
                        Text("相册访问未开启，请前往系统设置授予“完全访问”权限。")
                            .font(.footnote)
                            .foregroundColor(PPTheme.trashRose)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)

                        Button {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            Text("前往系统设置开启")
                                .font(.headline)
                                .foregroundColor(Color(red: 0.05, green: 0.07, blue: 0.10))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                                .background(PPTheme.iceSilver, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .padding(.horizontal, 24)
                    }
                } else {
                    Button {
                        Task {
                            await library.requestAuthorization()
                        }
                    } label: {
                        Text("开启本地相册整理")
                            .font(.headline)
                            .foregroundColor(Color(red: 0.05, green: 0.07, blue: 0.10))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(PPTheme.iceSilver, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .padding(.horizontal, 24)
                }

                Spacer().frame(height: 18)
            }
        }
    }
}

private struct FeaturePledgeRow: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .medium))
                .foregroundColor(PPTheme.frostBlue)
                .frame(width: 26, alignment: .center)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(PPTheme.textPrimary)
                Text(detail)
                    .font(.caption)
                    .foregroundColor(PPTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
