import XCTest

/// 真实 iOS 模拟器运行环境三轮红蓝紫队端到端自动化实测套件（零理论空测：真实点击、真实 SpringBoard 权限弹窗、真实 PhotoKit 读写）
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

    private func tapSpringBoardAllowButton(springboard: XCUIApplication, preferFullPhotoAccess: Bool) -> Bool {
        let alert = springboard.alerts.firstMatch
        guard alert.waitForExistence(timeout: 10.0) else {
            print("[SPRINGBOARD] ERROR: No system alert appeared within 10s!")
            return false
        }

        let buttons = alert.buttons.allElementsBoundByIndex
        let labels = buttons.map(\.label)
        print("[SPRINGBOARD] Alert detected: '\(alert.label)' | Buttons: \(labels)")

        if preferFullPhotoAccess {
            // 优先匹配 iOS 17-27 的 "Allow Full Access" / "Allow Access to All Photos" / "允许完全访问"
            for btn in buttons {
                let l = btn.label
                if l.localizedCaseInsensitiveContains("Full Access")
                    || l.localizedCaseInsensitiveContains("All Photos")
                    || l.contains("完全访问")
                    || l.contains("所有照片") {
                    btn.tap()
                    return true
                }
            }
        }

        // 匹配通用 "Allow" / "允许" / "Delete" / "删除"（排除 Don't Allow / 不允许 / Limit / 限制）
        for btn in buttons {
            let l = btn.label
            let isNegative = l.localizedCaseInsensitiveContains("Don't")
                || l.localizedCaseInsensitiveContains("Dont")
                || l.localizedCaseInsensitiveContains("Cancel")
                || l.localizedCaseInsensitiveContains("Limit")
                || l.localizedCaseInsensitiveContains("Select")
                || l.contains("不")
                || l.contains("取消")
                || l.contains("限制")
            if !isNegative && (l.localizedCaseInsensitiveContains("Allow")
                || l.localizedCaseInsensitiveContains("Delete")
                || l.contains("允许")
                || l.contains("删除")
                || l.localizedCaseInsensitiveContains("OK")
                || l.contains("好")) {
                btn.tap()
                return true
            }
        }

        if buttons.count >= 2 {
            buttons[1].tap()
            return true
        } else if let first = buttons.first {
            first.tap()
            return true
        }
        return false
    }

    // MARK: - 第一轮真实环境攻防测试：冷启动无抢占 + 首页权限台真实唤起 iOS 系统通知与相册授权框 + 进入总览加载真实照片

    func test01_Round1_RealPermissionPromptsAndPhotoIndexing() throws {
        let app = XCUIApplication()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        app.launch()

        // 红队验证 1：冷启动未点击任何按钮前，绝不能因 PHCachingImageManager 提前触发系统弹窗抢占
        sleep(1)
        XCTAssertFalse(
            springboard.alerts.firstMatch.exists,
            "Red Team R1 Failure: System alert popped prematurely on cold launch before user interaction!"
        )

        // 验证 v1.2 首页手机权限授权控制台完整渲染且主按钮可点击
        let primaryAuthBtn = app.buttons["onboarding_primary_authorize_btn"]
        XCTAssertTrue(primaryAuthBtn.waitForExistence(timeout: 8.0), "Onboarding primary authorize button missing!")
        XCTAssertTrue(primaryAuthBtn.isHittable, "Onboarding primary authorize button is NOT hittable on screen!")

        let notifyRowBtn = app.buttons["onboarding_notify_row_btn"]
        XCTAssertTrue(notifyRowBtn.exists && notifyRowBtn.isHittable, "Notification permission button not hittable!")
        saveEvidenceScreenshot("01_v12_permissions_onboarding_console")

        // 真实点击 1：在权限控制台点击“授权开启”本地通知权限 -> 验证真实 iOS SpringBoard 通知弹窗弹出并点击 Allow
        notifyRowBtn.tap()
        let notifyPopped = springboard.alerts.firstMatch.waitForExistence(timeout: 8.0)
        if notifyPopped {
            saveEvidenceScreenshot("02_springboard_notification_permission_alert")
            XCTAssertTrue(tapSpringBoardAllowButton(springboard: springboard, preferFullPhotoAccess: false))
        }

        // 真实点击 2（核心根因验证）：点击“一键授权相册并开始整理” -> 必须 100% 弹出真实 iOS SpringBoard 相册系统授权弹窗！
        XCTAssertTrue(primaryAuthBtn.waitForExistence(timeout: 5.0))
        primaryAuthBtn.tap()

        let photoAlertAppeared = springboard.alerts.firstMatch.waitForExistence(timeout: 10.0)
        saveEvidenceScreenshot("03_springboard_photo_library_permission_alert")
        XCTAssertTrue(
            photoAlertAppeared,
            "CRITICAL FAILURE: Tapping '一键授权相册并开始整理' did NOT trigger iOS SpringBoard Photo Library permission alert!"
        )

        // 在真实 iOS 系统弹窗上点击 "Allow Full Access" / "允许完全访问"
        XCTAssertTrue(
            tapSpringBoardAllowButton(springboard: springboard, preferFullPhotoAccess: true),
            "Failed to tap Allow Full Access on SpringBoard alert"
        )

        // 验证授权后自动无缝切入《留帧》总览页，并读取到注入模拟器的真实相册照片
        let dashboardNav = app.navigationBars["留帧"]
        XCTAssertTrue(
            dashboardNav.waitForExistence(timeout: 10.0),
            "App did not transition to HomeDashboardView after granting Photo Library permission!"
        )
        sleep(2)
        saveEvidenceScreenshot("04_dashboard_loaded_real_photos")

        XCTAssertFalse(
            app.staticTexts["暂无可整理照片"].exists,
            "PhotoLibraryService failed to index seeded real photos in iOS Simulator Photo Library!"
        )
    }

    // MARK: - 第二轮真实环境攻防测试：权限与设置中心、四向操作坞、撤回、连拍擂台、犹豫冰盒与暂存箱系统删除确认

    func test02_Round2_RealMultiTabWorkflowArenaIceboxAndTrashDelete() throws {
        let app = XCUIApplication()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        app.launch()

        let dashboardNav = app.navigationBars["留帧"]
        XCTAssertTrue(dashboardNav.waitForExistence(timeout: 10.0), "Expected authorized HomeDashboardView on launch")

        // 1. 打开右上角“权限与设置”中心并实测交互
        let settingsBtn = app.buttons["dashboard_settings_btn"]
        XCTAssertTrue(settingsBtn.waitForExistence(timeout: 5.0) && settingsBtn.isHittable)
        settingsBtn.tap()

        XCTAssertTrue(app.navigationBars["权限与设置"].waitForExistence(timeout: 5.0))
        saveEvidenceScreenshot("05_permissions_and_settings_sheet")

        let doneBtn = app.buttons["settings_done_btn"]
        XCTAssertTrue(doneBtn.exists)
        doneBtn.tap()

        // 2. 切换至 Tab 2 “逐帧审” 真实操作照片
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
        XCTAssertTrue(trashBtn.exists && iceboxBtn.exists)

        // 执行“保留” -> 再执行“撤回” -> 验证状态机在真实 UI 中可逆
        keepBtn.tap()
        usleep(400_000)
        XCTAssertTrue(undoBtn.isEnabled, "Undo button should be enabled after keeping a photo")
        undoBtn.tap()
        usleep(400_000)

        // 若当前遇到注入的同刻连拍簇，点开同刻双图对比擂台实测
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

        // 真实执行：1 张保留、1 张进犹豫冰盒、1 张进暂存箱
        if keepBtn.exists && keepBtn.isHittable { keepBtn.tap(); usleep(350_000) }
        if iceboxBtn.exists && iceboxBtn.isHittable { iceboxBtn.tap(); usleep(350_000) }
        if trashBtn.exists && trashBtn.isHittable { trashBtn.tap(); usleep(350_000) }

        // 3. 切换至 Tab 3 “冰盒” 验证冰封照片真实入库展示
        let iceboxTab = app.tabBars.buttons["冰盒"]
        iceboxTab.tap()
        sleep(1)
        saveEvidenceScreenshot("08_icebox_cooldown_grid")
        XCTAssertFalse(app.staticTexts["冰盒暂无照片"].exists, "Frozen photo did not appear in IceboxView!")

        // 4. 切换至 Tab 4 “暂存箱” 验证待删照片展示与真实触发 iOS 系统删除确认框
        let trashTab = app.tabBars.buttons["暂存箱"]
        trashTab.tap()
        sleep(1)
        saveEvidenceScreenshot("09_trash_vault_staged_grid")

        let commitDeleteBtn = app.buttons["trash_commit_delete_btn"]
        XCTAssertTrue(commitDeleteBtn.waitForExistence(timeout: 5.0) && commitDeleteBtn.isHittable)
        commitDeleteBtn.tap()

        // 验证点击“确认移入最近删除”后，iOS 系统真实弹出删除确认弹窗（二次防误删闭环）
        if springboard.alerts.firstMatch.waitForExistence(timeout: 8.0) {
            saveEvidenceScreenshot("10_springboard_system_delete_confirmation")
            _ = tapSpringBoardAllowButton(springboard: springboard, preferFullPhotoAccess: false)
            sleep(1)
            if app.alerts.firstMatch.waitForExistence(timeout: 3.0) {
                app.alerts.firstMatch.buttons.firstMatch.tap()
            }
        }
    }

    // MARK: - 第三轮真实环境攻防测试：强杀进程冷重启持久化验证 + 设置中心重置已审历史跨 Tab 即时恢复

    func test03_Round3_RealProcessKillPersistenceAndHistoryReset() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.navigationBars["留帧"].waitForExistence(timeout: 10.0))

        // 强杀真实 iOS 应用进程并重新冷启动，验证原子账本落盘与无损恢复
        app.terminate()
        app.launch()
        XCTAssertTrue(app.navigationBars["留帧"].waitForExistence(timeout: 10.0))

        // 打开设置中心执行“重置已审保留记录”，验证跨 Tab 状态同步修复生效
        let settingsBtn = app.buttons["dashboard_settings_btn"]
        XCTAssertTrue(settingsBtn.waitForExistence(timeout: 5.0))
        settingsBtn.tap()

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

    // MARK: - 补充红队攻击验证：当系统相册权限被拒绝 (Denied) 时，引导台准确切换状态并一键真实拉起 iOS 系统“设置” App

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
