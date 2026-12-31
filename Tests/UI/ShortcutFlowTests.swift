import XCTest

final class ShortcutFlowTests: XCTestCase {
    @MainActor func testLauncherRoutesNavigateWithoutRecording() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-isolated"]
        app.launchEnvironment["VELOQ_TEST_ID"] = UUID().uuidString
        app.launch()
        let apple = app.buttons["Use Apple Maps instead"]
        XCTAssertTrue(apple.waitForExistence(timeout: 8))
        apple.tap()
        app.buttons["Open dashboard"].tap()

        // Exercise the same custom URL opened by WidgetKit, using the real
        // app lifecycle with a disposable store. No GPS authorization needed.
        app.open(URL(string: "veloq://open/drive")!)
        let start = app.buttons["Start recording"]
        for _ in 0..<4 where !start.isHittable { app.swipeUp() }
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        XCTAssertTrue(start.isEnabled)
        XCTAssertFalse(app.buttons["Pause"].exists)
        XCTAssertFalse(app.buttons["End drive"].exists)

        app.open(URL(string: "veloq://open/garage")!)
        XCTAssertTrue(app.buttons["Add first vehicle"].waitForExistence(timeout: 8))

        app.open(URL(string: "veloq://open/history")!)
        XCTAssertTrue(app.staticTexts["No drives yet"].waitForExistence(timeout: 8))

        app.open(URL(string: "veloq://open/recaps")!)
        XCTAssertTrue(app.navigationBars["Driver record"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "recap-current-distance").firstMatch.waitForExistence(timeout: 8))
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "shortcut-recaps"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
