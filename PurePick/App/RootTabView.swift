import SwiftUI
import Photos
import UserNotifications
import UIKit

enum MainTab: Hashable {
    case dashboard
    case quickSwipe
    case miniGames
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
                    .transition(.opacity)
            } else {
                PermissionOnboardingView(library: library, permissions: permissions)
                    .transition(.opacity)
            }

            if permissions.isAppLocked && library.hasReadAccess {
                BiometricLockShieldView(permissions: permissions)
                    .transition(.opacity.combined(with: .scale(scale: 1.02)))
            }
        }
        .animation(PPTheme.springSmooth, value: library.hasReadAccess)
        .animation(PPTheme.springSmooth, value: permissions.isAppLocked)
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
                Label("首页", systemImage: "square.grid.2x2.fill")
            }
            .tag(MainTab.dashboard)

            NavigationStack {
                SwipeDeckContainerView(
                    scope: .lens(.allUnreviewed),
                    library: library,
                    ledger: ledger,
                    permissions: permissions,
                    isEmbeddedInTab: true,
                    onJumpToTrash: {
                        withAnimation(PPTheme.springSmooth) {
                            selectedTab = .trashVault
                        }
                    }
                )
            }
            .tabItem {
                Label("挑照片", systemImage: "photo.stack")
            }
            .tag(MainTab.quickSwipe)

            MiniGamesHubView(library: library, ledger: ledger)
                .tabItem {
                    Label("趣味玩", systemImage: "gamecontroller.fill")
                }
                .tag(MainTab.miniGames)

            IceboxView(library: library, ledger: ledger, permissions: permissions)
                .tabItem {
                    Label("待定", systemImage: "clock")
                }
                .badge(ledger.unlockedIceboxEntries().count)
                .tag(MainTab.icebox)

            TrashVaultView(library: library, ledger: ledger)
                .tabItem {
                    Label("待删", systemImage: "trash")
                }
                .badge(ledger.stagedTrash.count)
                .tag(MainTab.trashVault)
        }
        .tint(PPTheme.accentBlue)
    }
}

/// 面容 ID / 锁屏密码隐私遮罩（App Store 纯净毛玻璃风格）
private struct BiometricLockShieldView: View {
    @ObservedObject var permissions: DevicePermissionManager

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.regularMaterial)
                .ignoresSafeArea()

            VStack(spacing: 22) {
                ZStack {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(PPTheme.accentBlue.opacity(0.12))
                        .frame(width: 84, height: 84)

                    Image(systemName: permissions.biometricType == .faceID ? "faceid" : "lock.fill")
                        .font(.largeTitle)
                        .foregroundStyle(PPTheme.accentBlue)
                }

                VStack(spacing: 8) {
                    Text("已开启隐私保护")
                        .font(.title3.weight(.bold))
                        .foregroundColor(PPTheme.textPrimary)
                    Text("请验证\(permissions.biometricDisplayName)继续查看相册")
                        .font(.subheadline)
                        .foregroundColor(PPTheme.textSecondary)
                }

                Button {
                    Task { await permissions.unlockAppIfNeeded() }
                } label: {
                    Text("点击验证解锁")
                        .font(.body.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 36)
                        .frame(minHeight: 50)
                        .background(PPTheme.accentBlue, in: Capsule())
                }
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 25))
                .accessibilityIdentifier("biometric_unlock_btn")
                .accessibilityLabel("使用\(permissions.biometricDisplayName)解锁应用")
            }
            .padding(32)
        }
    }
}

/// 首次启动与手机权限开启引导页（纯正 App Store 干净通透配色 + 直白文案）
private struct PermissionOnboardingView: View {
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var permissions: DevicePermissionManager

    private var appVersionBadge: String {
        let ver = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.3.0"
        return "v\(ver) · 本地照片整理助手"
    }

    private var isDeniedOrRestricted: Bool {
        library.authorizationStatus == .denied || library.authorizationStatus == .restricted
    }

    var body: some View {
        ZStack {
            NordicCanvasBackground()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 22) {
                    headerSection
                        .padding(.top, 20)

                    if let diag = library.authorizationDiagnosticMessage {
                        diagnosticBanner(message: diag)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    permissionsConsoleCard

                    corePledgeCard
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
                .animation(PPTheme.springSmooth, value: library.authorizationDiagnosticMessage)
            }
            .safeAreaInset(edge: .bottom) {
                bottomActionDock
            }
        }
    }

    private var headerSection: some View {
        VStack(spacing: 12) {
            Text(appVersionBadge)
                .font(.caption.weight(.semibold))
                .foregroundColor(PPTheme.accentBlue)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(PPTheme.accentBlue.opacity(0.10), in: Capsule())

            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [PPTheme.accentBlue, Color(red: 0.22, green: 0.68, blue: 1.0)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 76, height: 76)
                    .shadow(color: PPTheme.accentBlue.opacity(0.28), radius: 14, y: 6)

                Image(systemName: "photo.stack.fill")
                    .font(.largeTitle)
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)

            VStack(spacing: 6) {
                Text("留帧")
                    .font(.largeTitle.weight(.bold))
                    .foregroundColor(PPTheme.textPrimary)

                Text("不自动乱删照片 · 每一张留还是删都由你决定")
                    .font(.subheadline)
                    .foregroundColor(PPTheme.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private func diagnosticBanner(message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.body)
                .foregroundColor(PPTheme.deleteRed)
                .padding(.top, 1)

            Text(message)
                .font(.caption)
                .foregroundColor(PPTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PPTheme.deleteRed.opacity(0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(PPTheme.deleteRed.opacity(0.25), lineWidth: 0.8)
        )
        .accessibilityIdentifier("onboarding_diagnostic_banner")
    }

    private var permissionsConsoleCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("手机权限开启", systemImage: "checkmark.shield.fill")
                    .font(.headline)
                    .foregroundColor(PPTheme.textPrimary)
                Spacer()
                Text("不联网 · 仅本机使用")
                    .font(.caption)
                    .foregroundColor(PPTheme.textSecondary)
            }

            // 1. 相册访问权限
            HStack(spacing: 12) {
                Image(systemName: "photo.on.rectangle")
                    .font(.title3)
                    .foregroundColor(PPTheme.accentBlue)
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("手机相册权限")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(PPTheme.textPrimary)
                        Text(library.permissionStatusTitle)
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(isDeniedOrRestricted ? PPTheme.deleteRed : PPTheme.accentBlue)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(
                                (isDeniedOrRestricted ? PPTheme.deleteRed : PPTheme.accentBlue).opacity(0.12),
                                in: Capsule()
                            )
                    }
                    Text("必选 · 读取相册照片、收藏与清理删除")
                        .font(.caption)
                        .foregroundColor(PPTheme.textSecondary)
                }

                Spacer()

                Button {
                    if isDeniedOrRestricted {
                        permissions.openSystemAppSettings()
                    } else {
                        Task { await library.requestAuthorization() }
                    }
                } label: {
                    Text(isDeniedOrRestricted ? "去设置" : (library.isRequestingAuthorization ? "请求中" : "获取"))
                        .font(.caption.weight(.bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 34)
                        .background(PPTheme.accentBlue, in: Capsule())
                }
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 17))
                .disabled(library.isRequestingAuthorization)
                .accessibilityIdentifier("onboarding_photo_row_btn")
            }

            Divider()

            // 2. 待定到期提醒通知
            HStack(spacing: 12) {
                Image(systemName: "bell.badge.fill")
                    .font(.title3)
                    .foregroundColor(PPTheme.warmOrange)
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 3) {
                    Text("待定到期提醒")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(PPTheme.textPrimary)
                    Text("可选 · 放进“待定”的照片满一天提醒你再看")
                        .font(.caption)
                        .foregroundColor(PPTheme.textSecondary)
                }

                Spacer()

                if permissions.notificationStatus == .denied {
                    Button("去开启") {
                        permissions.openSystemAppSettings()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(PPTheme.accentBlue)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 34)
                    .background(PPTheme.accentBlue.opacity(0.12), in: Capsule())
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 17))
                } else {
                    Button {
                        HapticEngine.shared.thresholdTick()
                        Task {
                            _ = await permissions.setIceboxReminder(
                                enabled: !permissions.isIceboxReminderEnabled,
                                nextUnlockDate: nil
                            )
                        }
                    } label: {
                        Text(permissions.isIceboxReminderEnabled ? "已开启" : "开启")
                            .font(.caption.weight(.bold))
                            .foregroundColor(permissions.isIceboxReminderEnabled ? PPTheme.keepGreen : PPTheme.accentBlue)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 34)
                            .background(
                                (permissions.isIceboxReminderEnabled ? PPTheme.keepGreen : PPTheme.accentBlue).opacity(0.14),
                                in: Capsule()
                            )
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 17))
                    .accessibilityIdentifier("onboarding_notify_row_btn")
                }
            }

            Divider()

            // 3. 面容 ID 隐私锁
            HStack(spacing: 12) {
                Image(systemName: permissions.biometricType == .faceID ? "faceid" : "lock.fill")
                    .font(.title3)
                    .foregroundColor(PPTheme.keepGreen)
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 3) {
                    Text("\(permissions.biometricDisplayName)上锁")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(PPTheme.textPrimary)
                    Text("可选 · 切回软件时验证本人身份保护隐私")
                        .font(.caption)
                        .foregroundColor(PPTheme.textSecondary)
                }

                Spacer()

                Button {
                    HapticEngine.shared.thresholdTick()
                    Task {
                        _ = await permissions.toggleBiometricLock(to: !permissions.isBiometricLockEnabled)
                    }
                } label: {
                    Text(permissions.isBiometricLockEnabled ? "已开启" : "开启")
                        .font(.caption.weight(.bold))
                        .foregroundColor(permissions.isBiometricLockEnabled ? PPTheme.keepGreen : PPTheme.accentBlue)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 34)
                        .background(
                            (permissions.isBiometricLockEnabled ? PPTheme.keepGreen : PPTheme.accentBlue).opacity(0.14),
                            in: Capsule()
                        )
                }
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 17))
                .accessibilityIdentifier("onboarding_biometric_row_btn")
            }
        }
        .padding(18)
        .frostedGlassCard(cornerRadius: 20)
    }

    private var corePledgeCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            FeaturePledgeRow(
                icon: "hand.draw.fill",
                tint: PPTheme.accentBlue,
                title: "右滑保留 · 左滑放待删",
                detail: "一张张亲眼挑，支持连拍照片上下同步放大对比清晰度。"
            )
            FeaturePledgeRow(
                icon: "clock.fill",
                tint: PPTheme.pendingIndigo,
                title: "拿不定主意先放“待定”",
                detail: "纠结的照片下滑放进待定区，隔一天再看更容易做决定。"
            )
            FeaturePledgeRow(
                icon: "checkmark.shield.fill",
                tint: PPTheme.keepGreen,
                title: "双重防误删保护",
                detail: "要删的照片先集中在“待删清单”核对，确认删除后仍可在系统最近删除保留 30 天。"
            )
        }
        .padding(18)
        .frostedGlassCard(cornerRadius: 20)
    }

    private var bottomActionDock: some View {
        VStack(spacing: 10) {
            if isDeniedOrRestricted {
                Button {
                    HapticEngine.shared.thresholdTick()
                    permissions.openSystemAppSettings()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "gearshape.fill")
                        Text("打开系统设置开启相册权限")
                    }
                    .font(.body.weight(.semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(PPTheme.accentBlue, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 16))
                .accessibilityIdentifier("onboarding_open_settings_primary_btn")
            } else {
                Button {
                    Task {
                        await library.requestAuthorization()
                    }
                } label: {
                    HStack(spacing: 10) {
                        if library.isRequestingAuthorization {
                            ProgressView()
                                .tint(.white)
                            Text("正在唤起相册授权（首次约需几秒）…")
                        } else {
                            Text("授权相册并开始挑选")
                        }
                    }
                    .font(.body.weight(.semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(PPTheme.accentBlue, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: PPTheme.accentBlue.opacity(0.26), radius: 12, y: 5)
                }
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 16))
                .disabled(library.isRequestingAuthorization)
                .accessibilityIdentifier("onboarding_primary_authorize_btn")
            }

            Button {
                HapticEngine.shared.thresholdTick()
                permissions.openSystemAppSettings()
            } label: {
                Text("需要手动修改权限？打开 iPhone 系统设置 →")
                    .font(.caption)
                    .foregroundColor(PPTheme.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 10))
            .accessibilityIdentifier("onboarding_open_settings_fallback_btn")
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(.ultraThinMaterial)
    }
}

private struct FeaturePledgeRow: View {
    let icon: String
    let tint: Color
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundColor(tint)
                .frame(width: 26, alignment: .center)
                .padding(.top, 2)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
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
