import SwiftUI
import Photos
import UserNotifications

/// 设置与权限中心（纯正 App Store / iOS 设置分组卡片风格 + 外观浅色/深色切换 + 直白文案）
struct PermissionsSettingsSheet: View {
    @ObservedObject var library: PhotoLibraryService
    @ObservedObject var ledger: DecisionLedgerStore
    @ObservedObject var permissions: DevicePermissionManager

    @Environment(\.dismiss) private var dismiss
    @State private var showResetHistoryConfirm: Bool = false
    @State private var statusBannerText: String?

    private let cooldownOptions: [(title: String, hours: Double)] = [
        ("6小时", 6.0),
        ("12小时", 12.0),
        ("24小时", 24.0),
        ("3天", 72.0)
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                NordicCanvasBackground()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        if let banner = statusBannerText {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(PPTheme.keepGreen)
                                Text(banner)
                                    .font(.footnote.weight(.medium))
                                    .foregroundColor(PPTheme.textPrimary)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .frostedGlassCard(cornerRadius: 14)
                            .transition(.move(edge: .top).combined(with: .opacity))
                        }

                        appearanceCard

                        permissionsCard

                        preferencesCard

                        privacyAndMaintenanceCard

                        versionFooter
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                    .animation(PPTheme.springSmooth, value: statusBannerText)
                }
            }
            .navigationTitle("设置与权限")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") {
                        dismiss()
                    }
                    .font(.body.weight(.semibold))
                    .foregroundColor(PPTheme.accentBlue)
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("settings_done_btn")
                }
            }
            .task {
                await permissions.refreshSystemPermissionStatuses()
            }
            .confirmationDialog(
                "重新整理之前已保留的照片？",
                isPresented: $showResetHistoryConfirm,
                titleVisibility: .visible
            ) {
                Button("确认重置已保留记录（不删任何照片）", role: .destructive) {
                    ledger.resetKeptReviewHistory()
                    HapticEngine.shared.undoTriggered()
                    statusBannerText = "已重置记录，之前保留过的照片现在可以重新挑选了。"
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("这不会改动或删除手机相册里的任何照片，只是把之前右滑保留过的照片重新放回“未整理”列表。待删清单和待定照片不受影响。")
            }
        }
    }

    // MARK: - 0. 外观与主题调色

    private var appearanceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("界面外观", systemImage: "paintbrush.fill")
                .font(.headline)
                .foregroundColor(PPTheme.textPrimary)

            Picker("界面外观", selection: $permissions.appearanceMode) {
                ForEach(AppAppearanceMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding(18)
        .frostedGlassCard(cornerRadius: 20)
    }

    // MARK: - 1. 手机系统权限

    private var permissionsCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("手机权限管理", systemImage: "checkmark.shield.fill")
                .font(.headline)
                .foregroundColor(PPTheme.textPrimary)

            // 相册权限
            HStack(spacing: 12) {
                Image(systemName: "photo.on.rectangle")
                    .font(.title3)
                    .foregroundColor(PPTheme.accentBlue)
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("手机相册访问")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(PPTheme.textPrimary)
                        statusPill(
                            text: library.permissionStatusTitle,
                            isHealthy: library.authorizationStatus == .authorized
                        )
                    }
                    Text(library.isLimitedAccess ? "当前仅授权部分照片，可添加更多或在系统设置改为完全访问" : "用于读取相册照片、收藏和移入最近删除")
                        .font(.caption)
                        .foregroundColor(PPTheme.textSecondary)
                }

                Spacer()

                if library.isLimitedAccess {
                    Button("添加照片") {
                        library.presentLimitedLibraryPicker()
                    }
                    .font(.caption.weight(.bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 34)
                    .background(PPTheme.accentBlue, in: Capsule())
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 17))
                } else {
                    Button("系统设置") {
                        permissions.openSystemAppSettings()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(PPTheme.accentBlue)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 34)
                    .background(PPTheme.accentBlue.opacity(0.12), in: Capsule())
                    .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 17))
                }
            }

            Divider()

            // 本地通知权限
            HStack(spacing: 12) {
                Image(systemName: "bell.badge.fill")
                    .font(.title3)
                    .foregroundColor(PPTheme.warmOrange)
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 3) {
                    Text("待定照片到期提醒")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(PPTheme.textPrimary)
                    Text(permissions.notificationStatus == .denied
                         ? "通知已在系统设置中关闭，点右侧可去开启"
                         : "放进“待定”的照片到时间后发一条本地通知提醒你")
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
                    .tint(PPTheme.keepGreen)
                    .accessibilityLabel("待定照片到期提醒")
                }
            }

            Divider()

            // 面容 ID 锁
            HStack(spacing: 12) {
                Image(systemName: permissions.biometricType == .faceID ? "faceid" : "lock.fill")
                    .font(.title3)
                    .foregroundColor(PPTheme.keepGreen)
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 3) {
                    Text("\(permissions.biometricDisplayName)上锁")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(PPTheme.textPrimary)
                    Text("开启后每次从后台切回软件时需验证身份")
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
                .tint(PPTheme.keepGreen)
                .accessibilityLabel("\(permissions.biometricDisplayName)隐私保护锁")
            }
        }
        .padding(18)
        .frostedGlassCard(cornerRadius: 20)
    }

    // MARK: - 2. 挑选习惯设置

    private var preferencesCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("挑选习惯", systemImage: "slider.horizontal.3")
                .font(.headline)
                .foregroundColor(PPTheme.textPrimary)

            Toggle(isOn: $permissions.isHapticsEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("触感震动反馈")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(PPTheme.textPrimary)
                    Text("滑动卡片、保留和删除时提供清脆的触感提示")
                        .font(.caption)
                        .foregroundColor(PPTheme.textSecondary)
                }
            }
            .tint(PPTheme.keepGreen)

            Divider()

            Toggle(isOn: $permissions.defaultShowXRay) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("默认显示照片详情")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(PPTheme.textPrimary)
                    Text("在照片底部显示格式、占用空间大小和清晰度参考")
                        .font(.caption)
                        .foregroundColor(PPTheme.textSecondary)
                }
            }
            .tint(PPTheme.keepGreen)

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("待定照片默认等待时间")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(PPTheme.textPrimary)

                Picker("等待时间", selection: $permissions.iceboxCooldownHours) {
                    ForEach(cooldownOptions, id: \.hours) { opt in
                        Text(opt.title).tag(opt.hours)
                    }
                }
                .pickerStyle(.segmented)
            }
        }
        .padding(18)
        .frostedGlassCard(cornerRadius: 20)
    }

    // MARK: - 3. 数据维护与隐私承诺

    private var privacyAndMaintenanceCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("隐私承诺与数据维护", systemImage: "externaldrive.fill.badge.checkmark")
                .font(.headline)
                .foregroundColor(PPTheme.textPrimary)

            Text("全程离线运行：本软件不连接任何外部服务器，照片读取、清晰度对比均在你的 iPhone 本地芯片完成。")
                .font(.caption)
                .foregroundColor(PPTheme.textSecondary)

            HStack(spacing: 12) {
                Button {
                    Task {
                        await library.reloadLibraryIndex()
                        HapticEngine.shared.keepConfirmed()
                        statusBannerText = "已刷新本地相册（共读取到 \(library.allStubs.count) 项照片/视频）。"
                    }
                } label: {
                    Label("重新扫描相册", systemImage: "arrow.clockwise")
                        .font(.caption.weight(.bold))
                        .foregroundColor(PPTheme.accentBlue)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(PPTheme.accentBlue.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 12))

                Button {
                    showResetHistoryConfirm = true
                } label: {
                    Label("重选已保留照片", systemImage: "arrow.counterclockwise")
                        .font(.caption.weight(.bold))
                        .foregroundColor(PPTheme.deleteRed)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(PPTheme.deleteRed.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(NordicPrimaryButtonStyle(cornerRadius: 12))
                .disabled(ledger.keptIDs.isEmpty)
                .opacity(ledger.keptIDs.isEmpty ? 0.45 : 1.0)
                .accessibilityIdentifier("settings_reset_history_btn")
            }
        }
        .padding(18)
        .frostedGlassCard(cornerRadius: 20)
    }

    private var versionFooter: some View {
        let shortVer = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.3.1"
        let buildNum = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "5"
        return HStack {
            Spacer()
            Text("留帧 PurePick  ·  v\(shortVer) (Build \(buildNum))  ·  100% 本地离线")
                .font(.caption2)
                .foregroundColor(PPTheme.textMuted)
            Spacer()
        }
        .padding(.top, 4)
    }

    private func statusPill(text: String, isHealthy: Bool) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .foregroundColor(isHealthy ? .white : PPTheme.accentBlue)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(
                isHealthy ? PPTheme.keepGreen : PPTheme.accentBlue.opacity(0.14),
                in: Capsule()
            )
    }
}
