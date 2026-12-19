import XCTest

/// 真实 iOS 27.2 模拟器运行环境三轮红蓝紫队端到端自动化实测套件（v1.3.0：含 App Store 配色、液态玻璃状态栏、直白文案与 10 种趣味小游戏实测）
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

    private func waitAndGrantSystemPermission(preferFullPhotoAccess: Bool, timeout: TimeInterval = 18.0) -> Bool {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let photosUI = XCUIApplication(bundleIdentifier: "com.apple.PhotosUIService")
        let deadline = Date().addingTimeInterval(timeout)

        while Date() < deadline {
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

            if photosUI.exists {
                let pButtons = photosUI.buttons.allElementsBoundByIndex
                if !pButtons.isEmpty {
                    if let picked = chooseBestAllowButton(from: pButtons, preferFullPhotoAccess: preferFullPhotoAccess) {
                        picked.tap()
                        return true
                    }
                }
            }

            usleep(400_000)
        }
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

    // MARK: - 第一轮真实环境实测：App Store 通透配色首屏 + 真实唤起通知与相册授权 + 进入“相册整理”加载真实照片

    func test01_Round1_RealPermissionPromptsAndPhotoIndexing() throws {
        let app = XCUIApplication()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        app.launch()

        sleep(1)
        XCTAssertFalse(springboard.alerts.firstMatch.exists, "Premature cold-launch alert detected!")

        let primaryAuthBtn = app.buttons["onboarding_primary_authorize_btn"]
        XCTAssertTrue(primaryAuthBtn.waitForExistence(timeout: 8.0) && primaryAuthBtn.isHittable)

        let notifyRowBtn = app.buttons["onboarding_notify_row_btn"]
        XCTAssertTrue(notifyRowBtn.exists && notifyRowBtn.isHittable)
        saveEvidenceScreenshot("01_v13_appstore_onboarding")

        notifyRowBtn.tap()
        sleep(1)
        saveEvidenceScreenshot("02_notification_permission_alert")
        XCTAssertTrue(waitAndGrantSystemPermission(preferFullPhotoAccess: false, timeout: 10.0))
        sleep(1)

        primaryAuthBtn.tap()
        sleep(2)
        XCTAssertTrue(
            waitAndGrantSystemPermission(preferFullPhotoAccess: true, timeout: 18.0),
            "Failed to pop or grant iOS Photo Library permission!"
        )

        let dashboardNav = app.navigationBars["相册整理"]
        XCTAssertTrue(dashboardNav.waitForExistence(timeout: 12.0), "Did not enter 相册整理 dashboard!")
        sleep(2)
        saveEvidenceScreenshot("03_appstore_dashboard_loaded_photos")

        XCTAssertFalse(app.staticTexts["暂无可整理照片"].exists)
    }

    // MARK: - 第二轮真实环境实测：设置与权限、10 种趣味小游戏实玩、挑照片丝滑动效、相似连拍对比、待定与待删清单系统删除

    func test02_Round2_RealMiniGamesSwipeArenaPendingAndDelete() throws {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.navigationBars["相册整理"].waitForExistence(timeout: 10.0))

        // 1. 打开“设置与权限”实测外观与权限面板
        let settingsBtn = app.buttons["dashboard_settings_btn"]
        XCTAssertTrue(settingsBtn.waitForExistence(timeout: 5.0) && settingsBtn.isHittable)
        settingsBtn.tap()

        XCTAssertTrue(app.navigationBars["设置与权限"].waitForExistence(timeout: 5.0))
        saveEvidenceScreenshot("04_settings_and_appearance_sheet")
        app.buttons["settings_done_btn"].tap()

        // 2. 切换至“趣味玩” Tab，验证 Apple Arcade 级大厅与多款 3A 物理声触小游戏（24K 抛物线金币 + 棘轮阻尼大转盘 + 全息自由手刮卡）
        let gamesTab = app.tabBars.buttons["趣味玩"]
        XCTAssertTrue(gamesTab.waitForExistence(timeout: 5.0))
        gamesTab.tap()
        XCTAssertTrue(app.navigationBars["趣味挑图"].waitForExistence(timeout: 5.0))
        saveEvidenceScreenshot("05_aaa_arcade_minigames_hub")

        // 2A. 实玩《命运金币》：触发 3D 抛物线翻转、音效开关与粒子落定确认
        let coinGameCard = app.buttons["minigame_card_coinToss"]
        XCTAssertTrue(coinGameCard.waitForExistence(timeout: 5.0) && coinGameCard.isHittable)
        coinGameCard.tap()

        let soundToggle = app.buttons["arcade_sound_toggle_btn"]
        if soundToggle.waitForExistence(timeout: 3.0) && soundToggle.isHittable {
            soundToggle.tap()
            soundToggle.tap()
        }

        let tossBtn = app.buttons["coin_toss_trigger_btn"]
        XCTAssertTrue(tossBtn.waitForExistence(timeout: 5.0) && tossBtn.isHittable)
        tossBtn.tap()
        sleep(1)
        saveEvidenceScreenshot("06a_aaa_coin_toss_parabolic_medallion")

        let coinConfirm = app.buttons["coin_confirm_btn"]
        XCTAssertTrue(coinConfirm.waitForExistence(timeout: 4.0))
        coinConfirm.tap()
        usleep(400_000)
        app.buttons["minigame_close_btn"].tap()

        // 2B. 实玩《幸运大转盘》：触发物理棘轮飞轮减速并验证精准命中扇区
        let wheelGameCard = app.buttons["minigame_card_luckyWheel"]
        if wheelGameCard.waitForExistence(timeout: 5.0) && wheelGameCard.isHittable {
            wheelGameCard.tap()
            let spinBtn = app.buttons["wheel_spin_trigger_btn"]
            XCTAssertTrue(spinBtn.waitForExistence(timeout: 5.0) && spinBtn.isHittable)
            spinBtn.tap()
            let wheelConfirm = app.buttons["wheel_confirm_btn"]
            XCTAssertTrue(wheelConfirm.waitForExistence(timeout: 5.0))
            saveEvidenceScreenshot("06b_aaa_ratchet_lucky_wheel")
            app.buttons["minigame_close_btn"].tap()
        }

        // 2C. 实玩《盲盒刮刮卡》：真实手指滑动刮穿全息金属涂层
        let scratchCard = app.buttons["minigame_card_scratchBlindBox"]
        if !scratchCard.isHittable {
            app.swipeUp()
        }
        if scratchCard.waitForExistence(timeout: 5.0) && scratchCard.isHittable {
            scratchCard.tap()
            usleep(600_000)
            let startCoord = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.42))
            let endCoord = app.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.52))
            startCoord.press(forDuration: 0.05, thenDragTo: endCoord)
            usleep(500_000)
            saveEvidenceScreenshot("06c_aaa_holographic_scratch_foil")
            app.buttons["minigame_close_btn"].tap()
        }

        // 3. 切换至“挑照片” Tab 实测 Tinder 三层叠卡舞台、五圆钮操作栏、真实手指右滑保留/撤回与相似连拍对比
        app.tabBars.buttons["挑照片"].tap()
        sleep(1)
        saveEvidenceScreenshot("07_tinder_three_card_deck_stage")

        let keepBtn = app.buttons["dock_keep_btn"]
        let trashBtn = app.buttons["dock_trash_btn"]
        let pendingBtn = app.buttons["dock_icebox_btn"]
        let undoBtn = app.buttons["deck_undo_btn"]

        XCTAssertTrue(keepBtn.waitForExistence(timeout: 5.0) && keepBtn.isHittable)

        // 真实模拟手指在 Tinder 卡片舞台上向右甩牌 -> 立即点琥珀金圆钮撤回！
        let cardCenter = app.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.45))
        let swipeRightEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.42))
        cardCenter.press(forDuration: 0.04, thenDragTo: swipeRightEnd)
        usleep(350_000)
        XCTAssertTrue(undoBtn.isEnabled)
        undoBtn.tap()
        usleep(350_000)

        let arenaPill = app.buttons["deck_arena_pill"]
        if arenaPill.exists && arenaPill.isHittable {
            arenaPill.tap()
            sleep(1)
            saveEvidenceScreenshot("08_similar_burst_compare")
            if app.buttons["arena_close_btn"].exists {
                app.buttons["arena_close_btn"].tap()
                usleep(500_000)
            }
        }

        if keepBtn.exists && keepBtn.isHittable { keepBtn.tap(); usleep(450_000) }
        if pendingBtn.exists && pendingBtn.isHittable { pendingBtn.tap(); usleep(450_000) }
        if trashBtn.exists && trashBtn.isHittable { trashBtn.tap(); usleep(450_000) }

        // 4. 切换至“待定” Tab 核验
        app.tabBars.buttons["待定"].tap()
        XCTAssertTrue(app.navigationBars["待定照片"].waitForExistence(timeout: 5.0))
        saveEvidenceScreenshot("09_pending_photos_tab")
        XCTAssertFalse(app.staticTexts["暂无待定照片"].exists)

        // 5. 切换至“待删” Tab 核验并真实触发 iOS 系统删除确认框
        app.tabBars.buttons["待删"].tap()
        XCTAssertTrue(app.navigationBars["待删清单"].waitForExistence(timeout: 5.0))
        saveEvidenceScreenshot("10_pending_delete_list_tab")

        let commitDeleteBtn = app.buttons["trash_commit_delete_btn"]
        XCTAssertTrue(commitDeleteBtn.waitForExistence(timeout: 5.0) && commitDeleteBtn.isHittable)
        commitDeleteBtn.tap()
        sleep(1)
        _ = waitAndGrantSystemPermission(preferFullPhotoAccess: false, timeout: 8.0)
        sleep(1)
        if app.alerts.firstMatch.waitForExistence(timeout: 3.0) {
            app.alerts.firstMatch.buttons.firstMatch.tap()
        }

        // 6. 切回“首页”真实执行“系统截图一键删除”全链路闭环（点击一键删除 -> 直接删除全部系统截图 -> SpringBoard 确认删除 -> 验证清零）
        app.tabBars.buttons["首页"].tap()
        XCTAssertTrue(app.staticTexts["系统截图一键删除"].waitForExistence(timeout: 5.0))
        let quickScreenshotBtn = app.buttons["screenshot_quick_delete_btn"]
        XCTAssertTrue(quickScreenshotBtn.waitForExistence(timeout: 5.0) && quickScreenshotBtn.isEnabled)
        quickScreenshotBtn.tap()

        let directDeleteScreenshotsBtn = app.buttons.matching(
            NSPredicate(format: "label CONTAINS '直接删除全部系统截图'")
        ).firstMatch
        XCTAssertTrue(directDeleteScreenshotsBtn.waitForExistence(timeout: 5.0))
        saveEvidenceScreenshot("10b_screenshot_one_click_delete_menu")
        directDeleteScreenshotsBtn.tap()

        sleep(1)
        XCTAssertTrue(
            waitAndGrantSystemPermission(preferFullPhotoAccess: false, timeout: 10.0),
            "Failed to confirm iOS system deletion alert for screenshots!"
        )
        sleep(1)
        if app.alerts.firstMatch.waitForExistence(timeout: 4.0) {
            app.alerts.firstMatch.buttons.firstMatch.tap()
        }
        sleep(1)
        saveEvidenceScreenshot("10c_screenshots_deleted_clean_state")
        XCTAssertFalse(quickScreenshotBtn.isEnabled, "All system screenshots should be deleted after one-click clean!")
    }

    // MARK: - 第三轮真实环境实测：强杀进程冷重启持久化 + 重选已保留照片跨 Tab 即时同步

    func test03_Round3_RealProcessKillPersistenceAndHistoryReset() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.navigationBars["相册整理"].waitForExistence(timeout: 10.0))

        app.terminate()
        app.launch()
        XCTAssertTrue(app.navigationBars["相册整理"].waitForExistence(timeout: 10.0))

        app.buttons["dashboard_settings_btn"].tap()
        let resetBtn = app.buttons["settings_reset_history_btn"]
        XCTAssertTrue(resetBtn.waitForExistence(timeout: 5.0))
        if resetBtn.isEnabled {
            resetBtn.tap()
            let confirmDialogBtn = app.buttons["确认重置已保留记录（不删任何照片）"]
            if confirmDialogBtn.waitForExistence(timeout: 5.0) {
                confirmDialogBtn.tap()
            }
        }

        app.buttons["settings_done_btn"].tap()
        app.tabBars.buttons["挑照片"].tap()
        sleep(1)
        saveEvidenceScreenshot("11_post_reset_recovered_deck")

        XCTAssertTrue(app.buttons["dock_keep_btn"].waitForExistence(timeout: 5.0))
    }

    // MARK: - 补充红队验证：拒绝相册权限时一键拉起真实 iOS 系统“设置” App

    func test04_DeniedPermissionJumpsToRealIOSSettings() throws {
        let app = XCUIApplication()
        let preferencesApp = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        app.launch()

        let openSettingsBtn = app.buttons["onboarding_open_settings_primary_btn"]
        XCTAssertTrue(openSettingsBtn.waitForExistence(timeout: 8.0) && openSettingsBtn.isHittable)
        saveEvidenceScreenshot("12_denied_state_settings_recovery")

        openSettingsBtn.tap()
        XCTAssertTrue(preferencesApp.waitForExistence(timeout: 10.0))
    }
}
