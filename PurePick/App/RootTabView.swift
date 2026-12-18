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
                    Label("精筛台", systemImage: "square.grid.2x2.fill")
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
                Label("逐帧刷", systemImage: "hand.draw.fill")
            }
            .tag(MainTab.quickSwipe)

            IceboxView(library: library, ledger: ledger)
                .tabItem {
                    Label("犹豫冰盒", systemImage: "snowflake")
                }
                .badge(ledger.unlockedIceboxEntries().count)
                .tag(MainTab.icebox)

            TrashVaultView(library: library, ledger: ledger)
                .tabItem {
                    Label("暂存箱", systemImage: "trash.circle.fill")
                }
                .badge(ledger.stagedTrash.count)
                .tag(MainTab.trashVault)
        }
        .tint(Color(red: 0.18, green: 0.90, blue: 0.62))
    }
}

/// 首次启动隐私与理念授权门卫页
private struct PermissionOnboardingView: View {
    @ObservedObject var library: PhotoLibraryService

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.05, green: 0.06, blue: 0.09),
                    Color(red: 0.09, green: 0.11, blue: 0.17)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 28) {
                Spacer()

                ZStack {
                    Circle()
                        .fill(Color(red: 0.18, green: 0.90, blue: 0.62).opacity(0.14))
                        .frame(width: 108, height: 108)
                    Image(systemName: "viewfinder.circle.fill")
                        .font(.system(size: 56, weight: .semibold))
                        .foregroundStyle(Color(red: 0.18, green: 0.90, blue: 0.62))
                }

                VStack(spacing: 10) {
                    Text("留帧 PurePick")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    Text("拒绝笼统归类盲删 · 每一帧去留皆由你亲手裁决")
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.72))
                        .multilineTextAlignment(.center)
                }

                VStack(alignment: .leading, spacing: 16) {
                    FeaturePledgeRow(
                        icon: "hand.tap.fill",
                        color: Color(red: 0.18, green: 0.90, blue: 0.62),
                        title: "100% 自主裁决权",
                        detail: "绝不替你预勾选批量删除；提供同刻双图同步缩放擂台与焦点 X-Ray 辅助肉眼甄别。"
                    )
                    FeaturePledgeRow(
                        icon: "snowflake",
                        color: Color(red: 0.35, green: 0.78, blue: 0.98),
                        title: "24h 犹豫冰盒",
                        detail: "纠结照片下滑冰封，不卡断心流，冷却 24 小时后再从容决定。"
                    )
                    FeaturePledgeRow(
                        icon: "lock.shield.fill",
                        color: Color(red: 1.00, green: 0.82, blue: 0.40),
                        title: "纯端侧离线 & 双重防误删",
                        detail: "零服务器、零联网上传；淘汰照片先入暂存箱二次核验，移交系统后仍享 30 天最近删除兜底。"
                    )
                }
                .padding(20)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .padding(.horizontal, 22)

                Spacer()

                if library.authorizationStatus == .denied || library.authorizationStatus == .restricted {
                    VStack(spacing: 12) {
                        Text("当前相册访问已被关闭，请在系统设置中开启“完全访问”以整理相册。")
                            .font(.footnote)
                            .foregroundColor(.orange)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)

                        Button {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            Text("前往系统设置开启权限")
                                .font(.headline)
                                .foregroundColor(.black)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                                .background(Color(red: 0.18, green: 0.90, blue: 0.62), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .padding(.horizontal, 24)
                    }
                } else {
                    Button {
                        Task {
                            await library.requestAuthorization()
                        }
                    } label: {
                        Text("授权访问本地相册")
                            .font(.headline)
                            .foregroundColor(.black)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(Color(red: 0.18, green: 0.90, blue: 0.62), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .padding(.horizontal, 24)
                }

                Spacer().frame(height: 16)
            }
        }
    }
}

private struct FeaturePledgeRow: View {
    let icon: String
    let color: Color
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(color)
                .frame(width: 30, alignment: .center)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                Text(detail)
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.68))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
