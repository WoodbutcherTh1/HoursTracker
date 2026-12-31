import XCTest

/// Drives the app for the 2027 design check and the promo captures, with the demo
/// data only. PNGs are written to `$PROMO_OUT` on the Mac (default
/// `/tmp/promo-2027`). Pass settings through xcodebuild with the `TEST_RUNNER_` prefix:
///
///   TEST_RUNNER_PROMO_OUT=/tmp/promo TEST_RUNNER_PROMO_FLAG=NO xcodebuild test \
///     -scheme HoursTracker -only-testing:HoursTrackerUITests/Promo2027Tests/testHomeHebrew
final class Promo2027Tests: XCTestCase {
    private let env = ProcessInfo.processInfo.environment
    private var flag: String { env["PROMO_FLAG"] ?? "YES" }
    private var is2027: Bool { flag == "YES" }

    override func setUp() { continueAfterFailure = true }

    // MARK: Screens

    func testHomeHebrew() { home("hebrew", "נועם לוי", "קפה הנהר", "01-clock-in-he") }
    func testHomeNetHebrew() {
        let app = launch("hebrew", pay: "net")
        pause(3)
        shot("01b-clock-in-net-he")
        app.terminate()
    }

    func testBreakHebrew() {
        let app = launch("hebrew")
        app.buttons["יצאתי להפסקה"].firstMatch.tap()
        pause(2)
        shot("qa-break-he")
        app.terminate()
    }

    /// Exports the real PDF; the share sheet stays open so the file can be copied
    /// out of the app container before the app wipes it.
    func testPDFHebrew() {
        let app = launch("hebrew")
        tab(app, "export")
        pause(1.5)
        shot("06b-export-screen-he")
        let export = app.buttons["ייצוא דוח"].firstMatch
        for _ in 0..<4 where !export.isHittable { app.swipeUp() }
        export.tap()
        pause(6)
        shot("06c-share-sheet-he")
        app.terminate()
    }

    func testHomeArabic() { home("arabic", "ليث حداد", "مقهى النهر", "07-clock-in-ar") }
    func testHomeEnglish() { home("english", "Alex Morgan", "Riverside Café", "07-clock-in-en") }

    private func home(_ language: String, _ name: String, _ place: String, _ file: String) {
        let app = launch(language, name: name, place: place)
        pause(3)
        shot(file)
        app.terminate()
    }

    func testHistoryHebrew() {
        let app = launch("hebrew")
        tab(app, "history")
        pause(2)
        shot("03-monthly-summary-he")
        app.terminate()
    }

    func testPayRulesHebrew() {
        let app = launch("hebrew")
        tab(app, "settings")
        tapID(app, "settings.group.work")
        pause(1)
        tapID(app, "settings.sub.pay")
        pause(1.5)
        shot("04-pay-rules-he")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        pause(1)
        tapID(app, "settings.sub.rules")
        pause(1.5)
        shot("04b-work-rules-he")
        app.terminate()
    }

    // MARK: 2027 tab bar checks

    func testTabBarBehaviour() throws {
        try XCTSkipUnless(is2027)
        for language in ["hebrew", "arabic", "english"] {
            let app = launch(language)
            let ids = ["home", "history", "payslips", "export", "settings"]
            let xs = ids.map { tabButton(app, $0).frame.midX }
            print("PROMO tab x \(language): \(xs)")
            let expected = language == "english" ? xs.sorted() : xs.sorted(by: >)
            XCTAssertEqual(xs, expected, "Tab order is wrong in \(language)")
            for id in ids {
                tabButton(app, id).tap()
                pause(0.8)
                XCTAssertTrue(tabButton(app, id).isSelected, "\(id) not selected in \(language)")
                print("PROMO \(language) \(id) frame \(tabButton(app, id).frame)")
                shot("qa-tab-\(language)-\(id)")
            }
            app.terminate()
        }
    }

    func testUnsavedAlertAndKeyboard() throws {
        try XCTSkipUnless(is2027)
        let app = launch("hebrew")
        tab(app, "settings")
        tapID(app, "settings.group.work")
        tapID(app, "settings.sub.pay")
        let rate = app.textFields["settings.hourlyRate"]
        XCTAssertTrue(rate.waitForExistence(timeout: 5))
        rate.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        pause(1)
        shot("qa-keyboard-up")
        XCTAssertFalse(tabButton(app, "home").exists, "Tab bar still there with the keyboard up")
        rate.typeText("7")
        app.navigationBars.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(tabButton(app, "home").waitForExistence(timeout: 5), "Tab bar did not come back")
        pause(1)
        tabButton(app, "home").tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5), "No unsaved-changes alert")
        pause(0.7)
        shot("qa-unsaved-alert")
        print("PROMO alert buttons: \(app.alerts.buttons.allElementsBoundByIndex.map(\.label))")
        XCTAssertTrue(tabButton(app, "settings").isSelected, "Left Settings before the alert was answered")
        app.terminate()
    }

    // MARK: Outside the app

    /// Adds the medium widget to the Home Screen through SpringBoard, if needed.
    func testWidgetHebrew() {
        _ = launch("hebrew")
        XCUIDevice.shared.press(.home)
        pause(2)
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // Second run: the widget is already there, just leave its page showing.
        if env["PROMO_WIDGET_ADDED"] != nil {
            shot("05-widget-he")
            return
        }
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 2.5)
        pause(1.5)
        if board.buttons["Edit"].waitForExistence(timeout: 3) { board.buttons["Edit"].tap() }
        let add = board.buttons["Add Widget"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5), "No Add Widget")
        add.tap()
        pause(2)
        let search = board.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5), "No widget search")
        search.tap()
        search.typeText("HoursTracker")
        pause(2)
        let row = board.cells.containing(NSPredicate(format: "label CONTAINS 'HoursTracker'")).firstMatch
        if row.exists { row.tap() } else { board.staticTexts["HoursTracker"].firstMatch.tap() }
        pause(2)
        board.swipeLeft() // small -> medium
        pause(1.5)
        board.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).firstMatch.tap()
        pause(2)
        if board.buttons["Done"].exists { board.buttons["Done"].tap() } else { XCUIDevice.shared.press(.home) }
        pause(3)
        shot("05-widget-he")
    }

    func testLiveActivityHebrew() {
        _ = launch("hebrew")
        pause(2)
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        pause(2)
        XCUIDevice.shared.press(.home) // wake, stays on the Lock Screen
        pause(1.5)
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for label in ["Always Allow", "Allow"] where board.buttons[label].exists {
            shot("qa-live-activity-prompt")
            board.buttons[label].tap()
            pause(1.5)
        }
        // Clear the simulator's own "Apple Intelligence" notification.
        let notice = board.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Apple Intelligence'")).firstMatch
        if notice.exists {
            notice.swipeLeft()
            pause(1)
            let clear = board.buttons["Clear"].firstMatch
            if clear.exists { clear.tap(); pause(1.5) }
        }
        shot("05b-live-activity-he")
    }

    // MARK: Clips (record with `simctl io recordVideo`; trim between the PROMO-MARK times)

    func testClipClockInOut() {
        let app = launch("hebrew", clockedIn: false)
        mark("start")
        pause(1.2)
        app.buttons["home.clockIn"].tap()
        XCTAssertTrue(app.buttons["home.clockOut"].waitForExistence(timeout: 5))
        pause(3)
        app.buttons["home.clockOut"].tap()
        pause(2.5)
        mark("end")
        app.terminate()
    }

    func testClipTabs() {
        let app = launch("hebrew")
        mark("start")
        pause(0.8)
        for id in ["history", "payslips", "export", "settings", "home"] {
            tabButton(app, id).tap()
            pause(0.6)
        }
        mark("end")
        app.terminate()
    }

    func testClipBreak() {
        let app = launch("hebrew", extra: ["TEMP_BREAK"])
        mark("start")
        pause(0.8)
        app.buttons["יצאתי להפסקה"].firstMatch.tap()
        pause(8.5)
        mark("end")
        app.terminate()
    }

    /// Needs a build whose verify screen is stubbed (`TEMP_OTP`), so that no real
    /// account or email is ever used. Skipped unless PROMO_OTP is set.
    func testClipOTP() throws {
        try XCTSkipUnless(env["PROMO_OTP"] != nil)
        let app = launch("hebrew", extra: ["TEMP_OTP"])
        tab(app, "settings")
        app.buttons["settings.account"].tap()
        let verify = app.buttons["אמת"].firstMatch
        XCTAssertTrue(verify.waitForExistence(timeout: 8))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        pause(1.5)
        let baseline = verify.frame
        func check(_ step: String) {
            let button = app.buttons["אמת"].firstMatch.exists ? app.buttons["אמת"].firstMatch : app.buttons["מאומת"].firstMatch
            print("PROMO otp \(step): \(button.frame)")
            XCTAssertEqual(button.frame.minY, baseline.minY, accuracy: 0.5, "Moved: \(step)")
        }
        check("start"); shot("qa-otp-empty")
        pause(9)
        check("idle 9 s"); shot("qa-otp-idle-hint")
        app.typeText("11111111")
        pause(2.5)
        check("wrong code"); shot("qa-otp-wrong")
        mark("start")
        for digit in "20272027" { app.typeText(String(digit)) }
        check("8 digits")
        pause(1.8)
        check("verified"); shot("qa-otp-verified")
        mark("end")
        app.terminate()
    }

    private func mark(_ name: String) { print("PROMO-MARK \(name) \(Date().timeIntervalSince1970)") }

    // MARK: Helpers

    private func launch(_ language: String, name: String = "נועם לוי", place: String = "קפה הנהר",
                        clockedIn: Bool = true, pay: String = "gross", extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["UITEST_SCREENSHOTS", "UITEST_LANG", language,
                               "-appLanguagePreference", language, "-hasSeenOnboarding.v1", "YES",
                               "-design2027", flag, "-homePayDisplayMode", pay,
                               "UITEST_WORKER_NAME", name, "UITEST_WORKPLACE_NAME", place]
            + (clockedIn ? ["UITEST_CLOCKED_IN_MINUTES", "205"] : []) + extra
        // The app's own clock, so its times agree with a 9:41 status bar.
        if let tz = env["PROMO_TZ"] { app.launchEnvironment["TZ"] = tz }
        // The first launch after an install sometimes comes up without these
        // arguments (consent screen, English): start it again when that happens.
        for _ in 0..<3 {
            if app.state != .notRunning { app.terminate() }
            _ = app.wait(for: .notRunning, timeout: 15)
            app.launch()
            let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
            if allow.waitForExistence(timeout: 2) { allow.tap() }
            if app.buttons[clockedIn ? "home.clockOut" : "home.clockIn"].waitForExistence(timeout: 30),
               !app.buttons["legal.accept"].exists { break }
        }
        pause(2.5) // launch splash
        XCTAssertFalse(app.buttons["legal.accept"].exists, "App launched without its arguments")
        return app
    }

    private func tabButton(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        if is2027 { return app.buttons["tab.\(id)"].firstMatch }
        // The native bar does not expose the identifiers; its order is fixed.
        let index = ["home", "history", "payslips", "export", "settings"].firstIndex(of: id) ?? 0
        return app.tabBars.firstMatch.buttons.element(boundBy: index)
    }

    private func tab(_ app: XCUIApplication, _ id: String) {
        XCTAssertTrue(tabButton(app, id).waitForExistence(timeout: 5))
        tabButton(app, id).tap()
        pause(1)
    }

    private func tapID(_ app: XCUIApplication, _ id: String) {
        let element = app.descendants(matching: .any)[id].firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 5), "\(id) not found")
        element.tap()
    }

    private func pause(_ seconds: TimeInterval) { Thread.sleep(forTimeInterval: seconds) }

    private func shot(_ name: String) {
        let dir = URL(fileURLWithPath: env["PROMO_OUT"] ?? "/tmp/promo-2027")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        do {
            try XCUIScreen.main.screenshot().pngRepresentation.write(to: dir.appendingPathComponent("\(name).png"))
        } catch { XCTFail("Could not write \(name): \(error)") }
    }
}
