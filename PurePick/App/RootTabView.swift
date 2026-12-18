import SwiftUI
import Photos
import UserNotifications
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
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 24))
                .accessibilityIdentifier("biometric_unlock_btn")
                .accessibilityLabel("使用\(permissions.biometricDisplayName)解锁应用")
            }
            .padding(32)
        }
    }
}

/// 首次启动与手机系统权限授权控制台（v1.2 清冷雾面玻璃版：一眼看清并一键获取全部手机权限，支持滚动与底部固定安全区）
private struct PermissionOnboardingView: View {
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var permissions: DevicePermissionManager

    private var appVersionBadge: String {
        let ver = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.2.0"
        return "v\(ver) · 纯本地离线引擎"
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
                        .padding(.top, 18)

                    if let diag = library.authorizationDiagnosticMessage {
                        diagnosticBanner(message: diag)
                    }

                    permissionsConsoleCard

                    corePledgeCard
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
            .safeAreaInset(edge: .bottom) {
                bottomActionDock
            }
        }
    }

    // MARK: - 顶部品牌与版本标识

    private var headerSection: some View {
        VStack(spacing: 12) {
            HStack {
                Text(appVersionBadge)
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(PPTheme.frostBlue)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(PPTheme.frostBlue.opacity(0.12), in: Capsule())
                    .overlay(Capsule().strokeBorder(PPTheme.frostBlue.opacity(0.28), lineWidth: 0.6))
            }

            ZStack {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(PPTheme.frostBlue.opacity(0.08))
                    .frame(width: 78, height: 78)
                    .frostedGlassCard(cornerRadius: 26, rimOpacity: 0.28)

                Image(systemName: "camera.aperture")
                    .font(.largeTitle.weight(.light))
                    .foregroundStyle(PPTheme.iceSilver)
            }
            .accessibilityHidden(true)

            VStack(spacing: 6) {
                Text("留帧 PurePick")
                    .font(.title2.weight(.semibold))
                    .tracking(0.8)
                    .foregroundColor(PPTheme.textPrimary)

                Text("不盲目归类群删 · 每一张去留皆由你亲眼定夺")
                    .font(.footnote)
                    .foregroundColor(PPTheme.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    // MARK: - 诊断反馈横幅（若系统拦截或未授权，明确告知原因）

    private func diagnosticBanner(message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.shield.fill")
                .font(.body)
                .foregroundColor(PPTheme.trashRose)
                .padding(.top, 1)

            Text(message)
                .font(.caption)
                .foregroundColor(PPTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PPTheme.trashRose.opacity(0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(PPTheme.trashRose.opacity(0.38), lineWidth: 0.8)
        )
        .accessibilityIdentifier("onboarding_diagnostic_banner")
    }

    // MARK: - 手机系统权限管理卡片（直达相册、通知与面容锁授权）

    private var permissionsConsoleCard: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Label("手机权限授权管理", systemImage: "checkmark.shield")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(PPTheme.textPrimary)
                Spacer()
                Text("零联网 · 仅本地调用")
                    .font(.caption2)
                    .foregroundColor(PPTheme.textMuted)
            }

            // 1. 相册读写管理权限（核心必选）
            HStack(spacing: 12) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.body.weight(.medium))
                    .foregroundColor(PPTheme.iceSilver)
                    .frame(width: 26)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("本地相册管理")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(PPTheme.textPrimary)
                        Text(library.permissionStatusTitle)
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(isDeniedOrRestricted ? PPTheme.trashRose : PPTheme.frostBlue)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(
                                (isDeniedOrRestricted ? PPTheme.trashRose : PPTheme.frostBlue).opacity(0.15),
                                in: Capsule()
                            )
                    }
                    Text("必选 · 用于离线读取原图、收藏与移入最近删除")
                        .font(.caption2)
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
                    Text(isDeniedOrRestricted ? "去设置" : (library.isRequestingAuthorization ? "请求中" : "获取权限"))
                        .font(.caption.weight(.semibold))
                        .foregroundColor(Color(red: 0.05, green: 0.07, blue: 0.10))
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(PPTheme.iceSilver, in: Capsule())
                }
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 18))
                .disabled(library.isRequestingAuthorization)
                .accessibilityIdentifier("onboarding_photo_row_btn")
            }

            Divider().background(Color.white.opacity(0.10))

            // 2. 本地通知权限（冰盒到期提醒，可选）
            HStack(spacing: 12) {
                Image(systemName: "bell.badge")
                    .font(.body.weight(.medium))
                    .foregroundColor(PPTheme.frostBlue)
                    .frame(width: 26)

                VStack(alignment: .leading, spacing: 3) {
                    Text("冰盒到期通知")
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(PPTheme.textPrimary)
                    Text("可选 · 纠结照片完成沉淀时发送本地提醒")
                        .font(.caption2)
                        .foregroundColor(PPTheme.textSecondary)
                }

                Spacer()

                if permissions.notificationStatus == .denied {
                    Button("去开启") {
                        permissions.openSystemAppSettings()
                    }
                    .font(.caption.weight(.medium))
                    .foregroundColor(PPTheme.frostBlue)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                    .background(PPTheme.frostBlue.opacity(0.14), in: Capsule())
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 18))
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
                        Text(permissions.isIceboxReminderEnabled ? "已开启 ✓" : "授权开启")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(permissions.isIceboxReminderEnabled ? PPTheme.keepMint : PPTheme.textPrimary)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 36)
                            .background(
                                permissions.isIceboxReminderEnabled
                                    ? PPTheme.keepMint.opacity(0.16)
                                    : Color.white.opacity(0.10),
                                in: Capsule()
                            )
                    }
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 18))
                    .accessibilityIdentifier("onboarding_notify_row_btn")
                }
            }

            Divider().background(Color.white.opacity(0.10))

            // 3. 面容 ID / 锁屏密码隐私保护（可选）
            HStack(spacing: 12) {
                Image(systemName: permissions.biometricType == .faceID ? "faceid" : "lock.shield")
                    .font(.body.weight(.medium))
                    .foregroundColor(PPTheme.keepMint)
                    .frame(width: 26)

                VStack(alignment: .leading, spacing: 3) {
                    Text("\(permissions.biometricDisplayName)隐私锁")
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(PPTheme.textPrimary)
                    Text("可选 · 后台切回时自动遮罩保护私密相册")
                        .font(.caption2)
                        .foregroundColor(PPTheme.textSecondary)
                }

                Spacer()

                Button {
                    HapticEngine.shared.thresholdTick()
                    Task {
                        _ = await permissions.toggleBiometricLock(to: !permissions.isBiometricLockEnabled)
                    }
                } label: {
                    Text(permissions.isBiometricLockEnabled ? "已开启 ✓" : "开启保护")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(permissions.isBiometricLockEnabled ? PPTheme.keepMint : PPTheme.textPrimary)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(
                            permissions.isBiometricLockEnabled
                                ? PPTheme.keepMint.opacity(0.16)
                                : Color.white.opacity(0.10),
                            in: Capsule()
                        )
                }
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 18))
                .accessibilityIdentifier("onboarding_biometric_row_btn")
            }
        }
        .padding(18)
        .frostedGlassCard(cornerRadius: 22, rimOpacity: 0.24)
    }

    // MARK: - 核心功能说明卡

    private var corePledgeCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            FeaturePledgeRow(
                icon: "hand.tap",
                title: "自主去留 · 双图联动验焦",
                detail: "连拍照片支持上下同屏同步放大对比，绝不替你预勾选盲删任何一张照片。"
            )
            FeaturePledgeRow(
                icon: "snowflake",
                title: "24 小时犹豫冰盒",
                detail: "纠结照片下滑暂存冰盒，沉淀一天后再从容决定。"
            )
            FeaturePledgeRow(
                icon: "archivebox",
                title: "暂存复核 · 系统最近删除 30 天兜底",
                detail: "待删照片先入暂存箱二次核对，确认清理后仍可在系统最近删除随时找回。"
            )
        }
        .padding(18)
        .frostedGlassCard(cornerRadius: 22, rimOpacity: 0.18)
    }

    // MARK: - 底部安全区固定主操作坞（高响应按压动画 + 系统设置直达兜底）

    private var bottomActionDock: some View {
        VStack(spacing: 10) {
            if isDeniedOrRestricted {
                Button {
                    HapticEngine.shared.thresholdTick()
                    permissions.openSystemAppSettings()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "gearshape.fill")
                        Text("打开 iPhone 系统设置开启相册权限")
                    }
                    .font(.body.weight(.semibold))
                    .foregroundColor(Color(red: 0.05, green: 0.07, blue: 0.10))
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(PPTheme.iceSilver, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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
                                .tint(Color(red: 0.05, green: 0.07, blue: 0.10))
                            Text("正在请求系统相册授权…")
                        } else {
                            Image(systemName: "checkmark.shield.fill")
                            Text("一键授权相册并开始整理")
                        }
                    }
                    .font(.body.weight(.semibold))
                    .foregroundColor(Color(red: 0.05, green: 0.07, blue: 0.10))
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(PPTheme.iceSilver, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 16))
                .disabled(library.isRequestingAuthorization)
                .accessibilityIdentifier("onboarding_primary_authorize_btn")
            }

            Button {
                HapticEngine.shared.thresholdTick()
                permissions.openSystemAppSettings()
            } label: {
                Text("未弹出系统授权框？点此直达 iPhone 系统设置手动开启 →")
                    .font(.caption)
                    .foregroundColor(PPTheme.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 10))
            .accessibilityIdentifier("onboarding_open_settings_fallback_btn")
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(
            LinearGradient(
                colors: [
                    PPTheme.canvasBottom.opacity(0.0),
                    PPTheme.canvasBottom.opacity(0.92),
                    PPTheme.canvasBottom
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }
}

private struct FeaturePledgeRow: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.callout.weight(.medium))
                .foregroundColor(PPTheme.frostBlue)
                .frame(width: 24, alignment: .center)
                .padding(.top, 2)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(PPTheme.textPrimary)
                Text(detail)
                    .font(.caption2)
                    .foregroundColor(PPTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
