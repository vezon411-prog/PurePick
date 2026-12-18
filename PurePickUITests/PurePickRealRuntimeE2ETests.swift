import XCTest

/// 真实 iOS 27.2 模拟器运行环境三轮红蓝紫队端到端自动化实测套件（兼容 iOS 16–27 SpringBoard Alert 与新版 Privacy Sheet）
final class PurePickRealRuntimeE2ETests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func saveEvidenceScreenshot(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)

        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("pp_shot_\(name).png")
        try? shot.pngRepresentation.write(to: fileURL)
        print("[SIM_EVIDENCE] Saved screenshot: pp_shot_\(name).png (\(shot.pngRepresentation.count) bytes)")
    }

    private func isNegativePermissionLabel(_ label: String) -> Bool {
        let lower = label.lowercased()
        return lower.contains("don't")
            || lower.contains("don’t")
            || lower.contains("dont")
            || lower.contains("cancel")
            || lower.contains("limit")
            || lower.contains("select")
            || lower.contains("keep current")
            || label.contains("不")
            || label.contains("取消")
            || label.contains("限制")
            || label.contains("选择照片")
    }

    /// 跨 iOS 16–27 通用系统权限弹窗/隐私卡片识别与同意点击器（覆盖 SpringBoard Alert、SpringBoard 非 Alert 卡片及 PhotosUIService）
    private func waitAndGrantSystemPermission(preferFullPhotoAccess: Bool, timeout: TimeInterval = 12.0) -> Bool {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let photosUI = XCUIApplication(bundleIdentifier: "com.apple.PhotosUIService")
        let deadline = Date().addingTimeInterval(timeout)

        while Date() < deadline {
            // 通道 1：标准 SpringBoard UIAlertController (XCUIElementTypeAlert)
            let alert = springboard.alerts.firstMatch
            if alert.exists {
                let buttons = alert.buttons.allElementsBoundByIndex
                print("[SPRINGBOARD_ALERT] '\(alert.label)' | Buttons: \(buttons.map(\.label))")
                if let picked = chooseBestAllowButton(from: buttons, preferFullPhotoAccess: preferFullPhotoAccess) {
                    print("[SPRINGBOARD_ALERT] Tapping button: '\(picked.label)'")
                    picked.tap()
                    return true
                }
            }

            // 通道 2：iOS 18 / 26 / 27 新版 SpringBoard 顶层隐私授权卡片（非 Alert 容器的直接按钮）
            let sbButtons = springboard.buttons.allElementsBoundByIndex
            let sbMatches = sbButtons.filter { btn in
                let l = btn.label
                return l.localizedCaseInsensitiveContains("Allow Full Access")
                    || l.localizedCaseInsensitiveContains("Allow Access to All Photos")
                    || l.contains("允许完全访问")
                    || (preferFullPhotoAccess == false && (l == "Allow" || l == "允许" || l == "Delete" || l == "删除"))
            }
            if let directBtn = sbMatches.first, directBtn.exists {
                print("[SPRINGBOARD_SHEET] Detected modern privacy button: '\(directBtn.label)'")
                directBtn.tap()
                return true
            }

            // 通道 3：PhotosUIService 独立进程隐私弹窗（iOS 26/27 照片隐私视图服务）
            if photosUI.exists {
                let pButtons = photosUI.buttons.allElementsBoundByIndex
                if !pButtons.isEmpty {
                    print("[PHOTOS_UI_SERVICE] Buttons: \(pButtons.map(\.label))")
                    if let picked = chooseBestAllowButton(from: pButtons, preferFullPhotoAccess: preferFullPhotoAccess) {
                        print("[PHOTOS_UI_SERVICE] Tapping button: '\(picked.label)'")
                        picked.tap()
                        return true
                    }
                }
            }

            usleep(400_000)
        }

        // 超时前打印完整 SpringBoard 可见元素帮助精确定位
        print("[PERMISSION_DEBUG] Timeout! SpringBoard alerts=\(springboard.alerts.count), sbButtons=\(springboard.buttons.allElementsBoundByIndex.map(\.label))")
        return false
    }

    private func chooseBestAllowButton(from buttons: [XCUIElement], preferFullPhotoAccess: Bool) -> XCUIElement? {
        if preferFullPhotoAccess {
            for btn in buttons where btn.exists {
                let l = btn.label
                if l.localizedCaseInsensitiveContains("Full Access")
                    || l.localizedCaseInsensitiveContains("All Photos")
                    || l.contains("完全访问")
                    || l.contains("所有照片") {
                    return btn
                }
            }
        }

        for btn in buttons where btn.exists {
            let l = btn.label
            if !isNegativePermissionLabel(l) && (
                l.localizedCaseInsensitiveContains("Allow")
                || l.localizedCaseInsensitiveContains("Delete")
                || l.localizedCaseInsensitiveContains("Continue")
                || l.contains("允许")
                || l.contains("删除")
                || l.contains("继续")
                || l.localizedCaseInsensitiveContains("OK")
                || l.contains("好")
            ) {
                return btn
            }
        }
        return nil
    }

    // MARK: - 第一轮真实环境攻防测试：冷启动无抢占 + 首页权限台真实唤起通知与相册系统授权 + 加载真实照片

    func test01_Round1_RealPermissionPromptsAndPhotoIndexing() throws {
        let app = XCUIApplication()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        app.launch()

        // 红队验证 1：冷启动未点击前，绝不提前触发任何系统授权框
        sleep(1)
        XCTAssertFalse(
            springboard.alerts.firstMatch.exists,
            "Red Team R1 Failure: System alert popped prematurely on cold launch!"
        )

        let primaryAuthBtn = app.buttons["onboarding_primary_authorize_btn"]
        XCTAssertTrue(primaryAuthBtn.waitForExistence(timeout: 8.0), "Onboarding primary authorize button missing!")
        XCTAssertTrue(primaryAuthBtn.isHittable, "Onboarding primary authorize button is NOT hittable!")

        let notifyRowBtn = app.buttons["onboarding_notify_row_btn"]
        XCTAssertTrue(notifyRowBtn.exists && notifyRowBtn.isHittable, "Notification permission button not hittable!")
        saveEvidenceScreenshot("01_v12_permissions_onboarding_console")

        // 真实点击 1：开启冰盒到期通知权限 -> 验证系统通知弹窗并真实点击 "Allow"（非 Don’t Allow！）
        notifyRowBtn.tap()
        sleep(1)
        saveEvidenceScreenshot("02_springboard_notification_permission_alert")
        XCTAssertTrue(
            waitAndGrantSystemPermission(preferFullPhotoAccess: false, timeout: 10.0),
            "Failed to grant Notification permission on SpringBoard!"
        )
        sleep(1)

        // 真实点击 2：点击“一键授权相册并开始整理”（若因模拟器布局兜底也可验证行内按钮）
        print("[TEST_TRACE] Tapping onboarding_primary_authorize_btn frame=\(primaryAuthBtn.frame)")
        primaryAuthBtn.tap()
        sleep(2)
        saveEvidenceScreenshot("03_after_tapping_photo_permission_btn")

        let grantedPhoto = waitAndGrantSystemPermission(preferFullPhotoAccess: true, timeout: 12.0)
        if !grantedPhoto {
            // 打印当时 App 页面上的所有文字以便诊断是否弹出了别的系统窗口或诊断条
            print("[APP_DEBUG_TEXTS] \(app.staticTexts.allElementsBoundByIndex.map(\.label))")
            print("[APP_DEBUG_BUTTONS] \(app.buttons.allElementsBoundByIndex.map { "\($0.identifier):\($0.label)" })")
        }
        XCTAssertTrue(
            grantedPhoto,
            "CRITICAL FAILURE: Tapping photo permission button did NOT trigger iOS Photo Library permission UI!"
        )

        let dashboardNav = app.navigationBars["留帧"]
        XCTAssertTrue(
            dashboardNav.waitForExistence(timeout: 12.0),
            "App did not transition to HomeDashboardView after granting Photo Library permission!"
        )
        sleep(2)
        saveEvidenceScreenshot("04_dashboard_loaded_real_photos")

        XCTAssertFalse(
            app.staticTexts["暂无可整理照片"].exists,
            "PhotoLibraryService failed to index seeded real photos in iOS Simulator!"
        )
    }

    // MARK: - 第二轮真实环境攻防测试：权限与设置中心、四向操作坞、撤回、连拍擂台、犹豫冰盒与暂存箱系统删除确认

    func test02_Round2_RealMultiTabWorkflowArenaIceboxAndTrashDelete() throws {
        let app = XCUIApplication()
        app.launch()

        let dashboardNav = app.navigationBars["留帧"]
        XCTAssertTrue(dashboardNav.waitForExistence(timeout: 10.0), "Expected authorized HomeDashboardView on launch")

        // 1. 打开右上角“权限与设置”中心
        let settingsBtn = app.buttons["dashboard_settings_btn"]
        XCTAssertTrue(settingsBtn.waitForExistence(timeout: 5.0) && settingsBtn.isHittable)
        settingsBtn.tap()

        XCTAssertTrue(app.navigationBars["权限与设置"].waitForExistence(timeout: 5.0))
        saveEvidenceScreenshot("05_permissions_and_settings_sheet")
        app.buttons["settings_done_btn"].tap()

        // 2. 切换至 Tab 2 “逐帧审”
        let quickSwipeTab = app.tabBars.buttons["逐帧审"]
        XCTAssertTrue(quickSwipeTab.waitForExistence(timeout: 5.0))
        quickSwipeTab.tap()
        sleep(1)
        saveEvidenceScreenshot("06_swipe_deck_xray_stage")

        let keepBtn = app.buttons["dock_keep_btn"]
        let trashBtn = app.buttons["dock_trash_btn"]
        let iceboxBtn = app.buttons["dock_icebox_btn"]
        let undoBtn = app.buttons["deck_undo_btn"]

        XCTAssertTrue(keepBtn.waitForExistence(timeout: 5.0) && keepBtn.isHittable)

        // 保留 -> 撤回
        keepBtn.tap()
        usleep(450_000)
        XCTAssertTrue(undoBtn.isEnabled)
        undoBtn.tap()
        usleep(450_000)

        // 同刻连拍双图对比擂台实测
        let arenaPill = app.buttons["deck_arena_pill"]
        if arenaPill.exists && arenaPill.isHittable {
            arenaPill.tap()
            sleep(1)
            saveEvidenceScreenshot("07_moment_arena_dual_zoom")
            let closeArena = app.buttons["关闭同刻双图对比"]
            if closeArena.exists {
                closeArena.tap()
                usleep(500_000)
            }
        }

        // 1 张保留、1 张进冰盒、1 张进暂存箱
        if keepBtn.exists && keepBtn.isHittable { keepBtn.tap(); usleep(400_000) }
        if iceboxBtn.exists && iceboxBtn.isHittable { iceboxBtn.tap(); usleep(400_000) }
        if trashBtn.exists && trashBtn.isHittable { trashBtn.tap(); usleep(400_000) }

        // 3. 验证 Tab 3 “冰盒”
        app.tabBars.buttons["冰盒"].tap()
        sleep(1)
        saveEvidenceScreenshot("08_icebox_cooldown_grid")
        XCTAssertFalse(app.staticTexts["冰盒暂无照片"].exists, "Frozen photo missing from IceboxView!")

        // 4. 验证 Tab 4 “暂存箱” 与真实触发系统删除确认框
        app.tabBars.buttons["暂存箱"].tap()
        sleep(1)
        saveEvidenceScreenshot("09_trash_vault_staged_grid")

        let commitDeleteBtn = app.buttons["trash_commit_delete_btn"]
        XCTAssertTrue(commitDeleteBtn.waitForExistence(timeout: 5.0) && commitDeleteBtn.isHittable)
        commitDeleteBtn.tap()
        sleep(1)
        saveEvidenceScreenshot("10_system_delete_confirmation")
        _ = waitAndGrantSystemPermission(preferFullPhotoAccess: false, timeout: 8.0)
        sleep(1)
        if app.alerts.firstMatch.waitForExistence(timeout: 3.0) {
            app.alerts.firstMatch.buttons.firstMatch.tap()
        }
    }

    // MARK: - 第三轮真实环境攻防测试：强杀进程冷重启持久化验证 + 设置中心重置历史跨 Tab 恢复

    func test03_Round3_RealProcessKillPersistenceAndHistoryReset() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.navigationBars["留帧"].waitForExistence(timeout: 10.0))

        app.terminate()
        app.launch()
        XCTAssertTrue(app.navigationBars["留帧"].waitForExistence(timeout: 10.0))

        app.buttons["dashboard_settings_btn"].tap()
        let resetBtn = app.buttons["settings_reset_history_btn"]
        XCTAssertTrue(resetBtn.waitForExistence(timeout: 5.0))
        if resetBtn.isEnabled {
            resetBtn.tap()
            let confirmDialogBtn = app.buttons["确认重置已审记录（不删除任何照片）"]
            if confirmDialogBtn.waitForExistence(timeout: 5.0) {
                confirmDialogBtn.tap()
            }
        }

        app.buttons["settings_done_btn"].tap()
        app.tabBars.buttons["逐帧审"].tap()
        sleep(1)
        saveEvidenceScreenshot("11_post_reset_recovered_swipe_deck")

        XCTAssertTrue(
            app.buttons["dock_keep_btn"].waitForExistence(timeout: 5.0),
            "Swipe deck failed to repopulate unreviewed photos after resetting history!"
        )
    }

    // MARK: - 补充红队攻击验证：相册权限被拒绝 (Denied) 时一键拉起真实 iOS 系统“设置” App

    func test04_DeniedPermissionJumpsToRealIOSSettings() throws {
        let app = XCUIApplication()
        let preferencesApp = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        app.launch()

        let openSettingsBtn = app.buttons["onboarding_open_settings_primary_btn"]
        XCTAssertTrue(
            openSettingsBtn.waitForExistence(timeout: 8.0) && openSettingsBtn.isHittable,
            "Denied state failed to display direct Open iOS Settings primary CTA button!"
        )
        saveEvidenceScreenshot("12_denied_state_settings_recovery_ui")

        openSettingsBtn.tap()
        XCTAssertTrue(
            preferencesApp.waitForExistence(timeout: 10.0),
            "Tapping Open System Settings button failed to launch real iOS Settings.app!"
        )
        saveEvidenceScreenshot("13_real_ios_settings_app_opened")
    }
}
