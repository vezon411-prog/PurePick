import Foundation
import Combine
import UIKit
import UserNotifications
import LocalAuthentication

/// 统一管理手机系统权限（本地通知、面容/密码隐私锁）与全局交互偏好（100% 离线端侧）
@MainActor
final class DevicePermissionManager: ObservableObject {
    private enum Keys {
        static let hapticsEnabled = "pp_pref_haptics_enabled"
        static let defaultXRayEnabled = "pp_pref_default_xray_enabled"
        static let iceboxNotifyEnabled = "pp_pref_icebox_notify_enabled"
        static let biometricLockEnabled = "pp_pref_biometric_lock_enabled"
        static let iceboxCooldownHours = "pp_pref_icebox_cooldown_hours"
        static let appearanceMode = "pp_pref_appearance_mode"
    }

    static let iceboxNotificationIdentifier = "com.purepick.photojudge.icebox.ready"

    @Published private(set) var notificationStatus: UNAuthorizationStatus = .notDetermined
    @Published private(set) var biometricType: LABiometryType = .none
    @Published private(set) var isAppLocked: Bool = false

    /// 防止系统 Face ID 弹窗引起 scenePhase (.active -> .inactive -> .active) 抖动导致的无限重入死循环
    private var isAuthenticating: Bool = false
    private var shouldAutoPromptOnNextActive: Bool = false

    @Published var isHapticsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isHapticsEnabled, forKey: Keys.hapticsEnabled)
            HapticEngine.shared.isEnabled = isHapticsEnabled
        }
    }

    @Published var defaultShowXRay: Bool {
        didSet {
            UserDefaults.standard.set(defaultShowXRay, forKey: Keys.defaultXRayEnabled)
        }
    }

    @Published var isIceboxReminderEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isIceboxReminderEnabled, forKey: Keys.iceboxNotifyEnabled)
        }
    }

    @Published private(set) var isBiometricLockEnabled: Bool

    @Published var iceboxCooldownHours: Double {
        didSet {
            let valid = [6.0, 12.0, 24.0, 72.0].contains(iceboxCooldownHours) ? iceboxCooldownHours : 24.0
            if iceboxCooldownHours != valid {
                iceboxCooldownHours = valid
            }
            UserDefaults.standard.set(valid, forKey: Keys.iceboxCooldownHours)
        }
    }

    @Published var appearanceMode: AppAppearanceMode {
        didSet {
            UserDefaults.standard.set(appearanceMode.rawValue, forKey: Keys.appearanceMode)
        }
    }

    init() {
        let defaults = UserDefaults.standard
        let haptics = defaults.object(forKey: Keys.hapticsEnabled) as? Bool ?? true
        let xray = defaults.object(forKey: Keys.defaultXRayEnabled) as? Bool ?? true
        let notify = defaults.object(forKey: Keys.iceboxNotifyEnabled) as? Bool ?? false
        let bioLock = defaults.object(forKey: Keys.biometricLockEnabled) as? Bool ?? false
        let savedHours = defaults.object(forKey: Keys.iceboxCooldownHours) as? Double ?? 24.0
        let savedAppearance = defaults.object(forKey: Keys.appearanceMode) as? Int ?? 0

        self.isHapticsEnabled = haptics
        self.defaultShowXRay = xray
        self.isIceboxReminderEnabled = notify
        self.isBiometricLockEnabled = bioLock
        self.iceboxCooldownHours = [6.0, 12.0, 24.0, 72.0].contains(savedHours) ? savedHours : 24.0
        self.appearanceMode = AppAppearanceMode(rawValue: savedAppearance) ?? .system
        self.isAppLocked = bioLock
        self.shouldAutoPromptOnNextActive = bioLock

        HapticEngine.shared.isEnabled = haptics
        refreshBiometricCapability()
    }

    // MARK: - 系统设置直达

    func openSystemAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString),
              UIApplication.shared.canOpenURL(url) else { return }
        UIApplication.shared.open(url)
    }

    // MARK: - 本地通知权限与冰盒冷却到期提醒

    func refreshSystemPermissionStatuses() async {
        refreshBiometricCapability()
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        self.notificationStatus = settings.authorizationStatus
        if settings.authorizationStatus == .denied && isIceboxReminderEnabled {
            isIceboxReminderEnabled = false
        }
    }

    /// 按需（Just-In-Time）请求本地通知权限并开启冰盒到期提醒
    func setIceboxReminder(enabled: Bool, nextUnlockDate: Date?) async -> Bool {
        if !enabled {
            isIceboxReminderEnabled = false
            UNUserNotificationCenter.current().removePendingNotificationRequests(
                withIdentifiers: [Self.iceboxNotificationIdentifier]
            )
            return false
        }

        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        self.notificationStatus = settings.authorizationStatus

        switch settings.authorizationStatus {
        case .notDetermined:
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
            await refreshSystemPermissionStatuses()
            isIceboxReminderEnabled = granted
            if granted {
                syncIceboxNotificationSchedule(earliestUnlockDate: nextUnlockDate)
            }
            return granted
        case .authorized, .provisional, .ephemeral:
            isIceboxReminderEnabled = true
            syncIceboxNotificationSchedule(earliestUnlockDate: nextUnlockDate)
            return true
        case .denied:
            isIceboxReminderEnabled = false
            return false
        @unknown default:
            isIceboxReminderEnabled = false
            return false
        }
    }

    /// 同步单一合并的端侧本地通知（对临期 <=5s 的条目自动钳制为 6s 触发，避免漏发）
    func syncIceboxNotificationSchedule(earliestUnlockDate: Date?) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.iceboxNotificationIdentifier])

        guard isIceboxReminderEnabled,
              let unlockDate = earliestUnlockDate else {
            return
        }

        let rawDelay = unlockDate.timeIntervalSinceNow
        guard rawDelay > 0 else { return }
        let safeDelay = max(6.0, rawDelay)

        let content = UNMutableNotificationContent()
        content.title = "待定照片可以重新挑选了"
        content.body = "之前放进“待定”的照片已经过了一天，现在打开留帧看看留还是删吧。"
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: safeDelay, repeats: false)
        let request = UNNotificationRequest(
            identifier: Self.iceboxNotificationIdentifier,
            content: content,
            trigger: trigger
        )
        center.add(request)
    }

    // MARK: - Face ID / 设备密码隐私保护锁

    var biometricDisplayName: String {
        switch biometricType {
        case .faceID: return "面容 ID (Face ID)"
        case .touchID: return "触控 ID (Touch ID)"
        default: return "设备锁屏密码"
        }
    }

    func refreshBiometricCapability() {
        let context = LAContext()
        var error: NSError?
        _ = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
        self.biometricType = context.biometryType
    }

    /// 开启或关闭隐私锁前先验证本人身份，防止误锁
    func toggleBiometricLock(to targetEnabled: Bool) async -> Bool {
        if !targetEnabled {
            let verified = await authenticateOwner(reason: "验证身份以关闭隐私保护锁")
            if verified {
                isBiometricLockEnabled = false
                isAppLocked = false
                shouldAutoPromptOnNextActive = false
                UserDefaults.standard.set(false, forKey: Keys.biometricLockEnabled)
            }
            return !isBiometricLockEnabled
        } else {
            let verified = await authenticateOwner(reason: "验证身份以开启留帧相册隐私保护锁")
            if verified {
                isBiometricLockEnabled = true
                isAppLocked = false
                shouldAutoPromptOnNextActive = false
                UserDefaults.standard.set(true, forKey: Keys.biometricLockEnabled)
                return true
            }
            return false
        }
    }

    /// 仅在真正退至后台 (.background) 时上锁，避免系统弹窗 (.inactive) 误锁
    func lockIfRequiredOnBackground() {
        if isBiometricLockEnabled {
            isAppLocked = true
            shouldAutoPromptOnNextActive = true
        }
    }

    /// 切回前台时单次自动唤起面容识别；若用户点取消则停留在雾面遮罩页，绝不死循环弹窗
    func autoUnlockOnForegroundIfEligible() async {
        guard isBiometricLockEnabled, isAppLocked, shouldAutoPromptOnNextActive, !isAuthenticating else {
            return
        }
        shouldAutoPromptOnNextActive = false
        await unlockAppIfNeeded()
    }

    /// 用户手动点击“验证解锁”按钮或首次前台自动解锁时调用
    func unlockAppIfNeeded() async {
        guard isBiometricLockEnabled, isAppLocked, !isAuthenticating else { return }
        let passed = await authenticateOwner(reason: "解锁以继续审阅您的私密相册")
        if passed {
            isAppLocked = false
            shouldAutoPromptOnNextActive = false
        }
    }

    private func authenticateOwner(reason: String) async -> Bool {
        guard !isAuthenticating else { return false }
        isAuthenticating = true
        defer { isAuthenticating = false }

        let context = LAContext()
        var authError: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &authError) else {
            return false
        }
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            return false
        }
    }
}
