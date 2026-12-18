import SwiftUI
import Photos
import UserNotifications

/// Apple HIG 手机权限与审阅偏好中心（集中可视化管理相册权限、本地冰盒提醒、面容隐私锁与维护选项）
struct PermissionsSettingsSheet: View {
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var ledger: DecisionLedgerStore
    @ObservedObject var permissions: DevicePermissionManager

    @Environment(\.dismiss) private var dismiss
    @State private var showResetHistoryConfirm: Bool = false
    @State private var statusBannerText: String?

    private let cooldownOptions: [(title: String, hours: Double)] = [
        ("6h", 6.0),
        ("12h", 12.0),
        ("24h", 24.0),
        ("72h", 72.0)
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                NordicCanvasBackground()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 22) {
                        if let banner = statusBannerText {
                            Text(banner)
                                .font(.caption.weight(.medium))
                                .foregroundColor(PPTheme.keepMint)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .frostedGlassCard(cornerRadius: 14, rimOpacity: 0.20)
                        }

                        permissionsCard

                        preferencesCard

                        privacyAndMaintenanceCard

                        versionFooter
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                }
            }
            .navigationTitle("权限与设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") {
                        dismiss()
                    }
                    .font(.body.weight(.medium))
                    .foregroundColor(PPTheme.iceSilver)
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("settings_done_btn")
                }
            }
            .task {
                await permissions.refreshSystemPermissionStatuses()
            }
            .confirmationDialog(
                "重置“已审保留”记录？",
                isPresented: $showResetHistoryConfirm,
                titleVisibility: .visible
            ) {
                Button("确认重置已审记录（不删除任何照片）", role: .destructive) {
                    ledger.resetKeptReviewHistory()
                    HapticEngine.shared.undoTriggered()
                    statusBannerText = "已重置“已审保留”记录，所有照片可重新逐张审阅。"
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("重置后不会改动或删除系统相册中的任何照片，仅将之前右滑保留过的照片重新放回待审列表。暂存箱与冰盒记录不受影响。")
            }
        }
    }

    // MARK: - 1. 手机系统权限状态与管理

    private var permissionsCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("手机系统权限", systemImage: "checkmark.shield")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(PPTheme.textPrimary)

            // 权限 A：相册读写权限
            HStack(spacing: 12) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.body)
                    .foregroundColor(PPTheme.frostBlue)
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("本地相册读写")
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(PPTheme.textPrimary)
                        statusPill(
                            text: library.permissionStatusTitle,
                            isHealthy: library.authorizationStatus == .authorized
                        )
                    }
                    Text(library.isLimitedAccess ? "当前为部分授权，可添加照片或在系统设置改为完全访问" : "用于离线浏览原图、标记收藏与移入最近删除")
                        .font(.caption)
                        .foregroundColor(PPTheme.textSecondary)
                }

                Spacer()

                if library.isLimitedAccess {
                    Button("扩展") {
                        library.presentLimitedLibraryPicker()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(Color(red: 0.05, green: 0.07, blue: 0.10))
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                    .background(PPTheme.iceSilver, in: Capsule())
                } else {
                    Button("系统设置") {
                        permissions.openSystemAppSettings()
                    }
                    .font(.caption.weight(.medium))
                    .foregroundColor(PPTheme.textPrimary)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                    .background(Color.white.opacity(0.08), in: Capsule())
                }
            }

            Divider().background(Color.white.opacity(0.10))

            // 权限 B：本地通知权限（冰盒到期提醒）
            HStack(spacing: 12) {
                Image(systemName: "bell.badge")
                    .font(.body)
                    .foregroundColor(PPTheme.frostBlue)
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 3) {
                    Text("冰盒冷却到期提醒")
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(PPTheme.textPrimary)
                    Text(permissions.notificationStatus == .denied
                         ? "通知权限已在系统设置中关闭，点击右侧可前往开启"
                         : "照片在犹豫冰盒完成沉淀时发送一条本地提醒")
                        .font(.caption)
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
                } else {
                    Toggle("", isOn: Binding(
                        get: { permissions.isIceboxReminderEnabled },
                        set: { target in
                            Task {
                                _ = await permissions.setIceboxReminder(
                                    enabled: target,
                                    nextUnlockDate: ledger.earliestPendingIceboxUnlockDate
                                )
                            }
                        }
                    ))
                    .labelsHidden()
                    .tint(PPTheme.keepMint)
                    .accessibilityLabel("冰盒冷却到期本地提醒")
                }
            }

            Divider().background(Color.white.opacity(0.10))

            // 权限 C：Face ID / 密码隐私锁
            HStack(spacing: 12) {
                Image(systemName: permissions.biometricType == .faceID ? "faceid" : "lock.fill")
                    .font(.body)
                    .foregroundColor(PPTheme.frostBlue)
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 3) {
                    Text("\(permissions.biometricDisplayName)隐私锁")
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(PPTheme.textPrimary)
                    Text("开启后每次从后台切回应用时自动遮罩保护相册")
                        .font(.caption)
                        .foregroundColor(PPTheme.textSecondary)
                }

                Spacer()

                Toggle("", isOn: Binding(
                    get: { permissions.isBiometricLockEnabled },
                    set: { target in
                        Task {
                            _ = await permissions.toggleBiometricLock(to: target)
                        }
                    }
                ))
                .labelsHidden()
                .tint(PPTheme.keepMint)
                .accessibilityLabel("\(permissions.biometricDisplayName)隐私保护锁")
            }
        }
        .padding(18)
        .frostedGlassCard(cornerRadius: 22, rimOpacity: 0.22)
    }

    // MARK: - 2. 审阅手感与偏好

    private var preferencesCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("审阅手感与偏好", systemImage: "slider.horizontal.3")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(PPTheme.textPrimary)

            Toggle(isOn: $permissions.isHapticsEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("触感震动反馈")
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(PPTheme.textPrimary)
                    Text("滑卡过线、守擂晋级与完成冲刺时提供细腻触觉确认")
                        .font(.caption)
                        .foregroundColor(PPTheme.textSecondary)
                }
            }
            .tint(PPTheme.keepMint)

            Divider().background(Color.white.opacity(0.10))

            Toggle(isOn: $permissions.defaultShowXRay) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("默认显示照片信息透视条")
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(PPTheme.textPrimary)
                    Text("在卡片底部展示格式、文件体积与清晰度参考分")
                        .font(.caption)
                        .foregroundColor(PPTheme.textSecondary)
                }
            }
            .tint(PPTheme.keepMint)

            Divider().background(Color.white.opacity(0.10))

            VStack(alignment: .leading, spacing: 10) {
                Text("犹豫冰盒默认沉淀时长")
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(PPTheme.textPrimary)

                Picker("沉淀时长", selection: $permissions.iceboxCooldownHours) {
                    ForEach(cooldownOptions, id: \.hours) { opt in
                        Text(opt.title).tag(opt.hours)
                    }
                }
                .pickerStyle(.segmented)
            }
        }
        .padding(18)
        .frostedGlassCard(cornerRadius: 22, rimOpacity: 0.20)
    }

    // MARK: - 3. 隐私透明声明与存储维护

    private var privacyAndMaintenanceCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("隐私透明与数据维护", systemImage: "externaldrive.badge.checkmark")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(PPTheme.textPrimary)

            Text("• 零网络传输：留帧未接入任何远程服务器、统计 SDK 或广告追踪，所有图像清晰度与连拍计算均在您的 iPhone 本地芯片离线完成。")
                .font(.caption)
                .foregroundColor(PPTheme.textSecondary)

            HStack(spacing: 12) {
                Button {
                    Task {
                        await library.reloadLibraryIndex()
                        HapticEngine.shared.keepConfirmed()
                        statusBannerText = "已完成本地相册目录校准（共 \(library.allStubs.count) 项媒体）。"
                    }
                } label: {
                    Label("重新校准相册索引", systemImage: "arrow.clockwise")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(PPTheme.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                Button {
                    showResetHistoryConfirm = true
                } label: {
                    Label("重置已审保留记录", systemImage: "arrow.counterclockwise")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(PPTheme.trashRose)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(PPTheme.trashRose.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .disabled(ledger.keptIDs.isEmpty)
                .opacity(ledger.keptIDs.isEmpty ? 0.45 : 1.0)
                .accessibilityIdentifier("settings_reset_history_btn")
            }
        }
        .padding(18)
        .frostedGlassCard(cornerRadius: 22, rimOpacity: 0.18)
    }

    private var versionFooter: some View {
        let shortVer = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.1.0"
        let buildNum = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "2"
        return HStack {
            Spacer()
            Text("留帧 PurePick  ·  v\(shortVer) (Build \(buildNum))  ·  100% On-Device")
                .font(.caption2)
                .foregroundColor(PPTheme.textMuted)
            Spacer()
        }
        .padding(.top, 4)
    }

    private func statusPill(text: String, isHealthy: Bool) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundColor(isHealthy ? Color(red: 0.05, green: 0.07, blue: 0.10) : PPTheme.frostBlue)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(
                isHealthy ? PPTheme.keepMint : PPTheme.frostBlue.opacity(0.16),
                in: Capsule()
            )
    }
}
