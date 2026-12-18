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
    @ObservedObject var permissions: DevicePermissionManager

    @State private var selectedTab: MainTab = .dashboard

    var body: some View {
        ZStack {
            if library.hasReadAccess {
                authorizedTabContainer
            } else {
                PermissionOnboardingView(library: library, permissions: permissions)
            }

            if permissions.isAppLocked && library.hasReadAccess {
                BiometricLockShieldView(permissions: permissions)
                    .transition(.opacity)
            }
        }
    }

    private var authorizedTabContainer: some View {
        TabView(selection: $selectedTab) {
            HomeDashboardView(
                library: library,
                ledger: ledger,
                permissions: permissions,
                selectedTab: $selectedTab
            )
            .tabItem {
                Label("总览", systemImage: "square.grid.2x2")
            }
            .tag(MainTab.dashboard)

            NavigationStack {
                SwipeDeckContainerView(
                    scope: .lens(.allUnreviewed),
                    library: library,
                    ledger: ledger,
                    permissions: permissions,
                    isEmbeddedInTab: true,
                    onJumpToTrash: { selectedTab = .trashVault }
                )
            }
            .tabItem {
                Label("逐帧审", systemImage: "square.on.square")
            }
            .tag(MainTab.quickSwipe)

            IceboxView(library: library, ledger: ledger, permissions: permissions)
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

/// 面容 ID / 锁屏密码隐私遮罩（切回前台时保护私密相册与暂存箱）
private struct BiometricLockShieldView: View {
    @ObservedObject var permissions: DevicePermissionManager

    var body: some View {
        ZStack {
            NordicCanvasBackground()

            VStack(spacing: 22) {
                ZStack {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .fill(PPTheme.frostBlue.opacity(0.08))
                        .frame(width: 88, height: 88)
                        .frostedGlassCard(cornerRadius: 26, rimOpacity: 0.28)

                    Image(systemName: permissions.biometricType == .faceID ? "faceid" : "lock.shield")
                        .font(.largeTitle)
                        .foregroundStyle(PPTheme.iceSilver)
                }

                VStack(spacing: 8) {
                    Text("留帧已锁定")
                        .font(.title3.weight(.semibold))
                        .foregroundColor(PPTheme.textPrimary)
                    Text("请验证\(permissions.biometricDisplayName)以继续浏览相册")
                        .font(.footnote)
                        .foregroundColor(PPTheme.textSecondary)
                }

                Button {
                    Task { await permissions.unlockAppIfNeeded() }
                } label: {
                    Text("验证解锁")
                        .font(.body.weight(.semibold))
                        .foregroundColor(Color(red: 0.05, green: 0.07, blue: 0.10))
                        .padding(.horizontal, 36)
                        .frame(minHeight: 48)
                        .background(PPTheme.iceSilver, in: Capsule())
                }
                .accessibilityLabel("使用\(permissions.biometricDisplayName)解锁应用")
            }
            .padding(32)
        }
    }
}

/// 首次启动隐私与相册授权引导页（遵循 Apple HIG Pre-Permission 规范）
private struct PermissionOnboardingView: View {
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var permissions: DevicePermissionManager

    var body: some View {
        ZStack {
            NordicCanvasBackground()

            VStack(spacing: 26) {
                Spacer()

                ZStack {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(PPTheme.frostBlue.opacity(0.08))
                        .frame(width: 92, height: 92)
                        .frostedGlassCard(cornerRadius: 28, rimOpacity: 0.28)

                    Image(systemName: "camera.aperture")
                        .font(.largeTitle.weight(.light))
                        .foregroundStyle(PPTheme.iceSilver)
                }
                .accessibilityHidden(true)

                VStack(spacing: 10) {
                    Text("留帧 PurePick")
                        .font(.title.weight(.semibold))
                        .tracking(1.0)
                        .foregroundColor(PPTheme.textPrimary)

                    Text("不盲目归类群删 · 每一张去留皆由你亲眼定夺")
                        .font(.subheadline)
                        .foregroundColor(PPTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }

                VStack(alignment: .leading, spacing: 18) {
                    FeaturePledgeRow(
                        icon: "hand.tap",
                        title: "自主去留 · 双图联动验焦",
                        detail: "连拍照片支持上下同屏同步放大对比，绝不替你预勾选删除任何一张照片。"
                    )
                    FeaturePledgeRow(
                        icon: "snowflake",
                        title: "24 小时犹豫冰盒",
                        detail: "拿不定主意的照片下滑暂存冰盒，不打断心流，沉淀一天后再从容决定。"
                    )
                    FeaturePledgeRow(
                        icon: "lock.shield",
                        title: "纯本地离线 · 双重防误删",
                        detail: "零联网上传；待删照片先入暂存箱核对，确认清理后仍可在系统最近删除保留 30 天。"
                    )
                }
                .padding(22)
                .frostedGlassCard(cornerRadius: 24, rimOpacity: 0.22)
                .padding(.horizontal, 20)

                Spacer()

                if library.authorizationStatus == .denied || library.authorizationStatus == .restricted {
                    VStack(spacing: 14) {
                        Text("相册访问权限当前已关闭，请在 iPhone 系统设置中将照片权限设为“完全访问”。")
                            .font(.footnote)
                            .foregroundColor(PPTheme.trashRose)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)

                        Button {
                            permissions.openSystemAppSettings()
                        } label: {
                            Text("前往系统设置开启相册权限")
                                .font(.body.weight(.semibold))
                                .foregroundColor(Color(red: 0.05, green: 0.07, blue: 0.10))
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .background(PPTheme.iceSilver, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .padding(.horizontal, 22)
                        .accessibilityHint("跳转到 iOS 系统设置开启留帧的相册读写权限")
                    }
                } else {
                    Button {
                        Task {
                            await library.requestAuthorization()
                        }
                    } label: {
                        Text("授权访问本地相册")
                            .font(.body.weight(.semibold))
                            .foregroundColor(Color(red: 0.05, green: 0.07, blue: 0.10))
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(PPTheme.iceSilver, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .padding(.horizontal, 22)
                    .accessibilityHint("弹出 iOS 系统相册授权框，建议选择允许完全访问")
                }

                Spacer().frame(height: 16)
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
                .font(.body.weight(.medium))
                .foregroundColor(PPTheme.frostBlue)
                .frame(width: 26, alignment: .center)
                .padding(.top, 2)
                .accessibilityHidden(true)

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
        .accessibilityElement(children: .combine)
    }
}
