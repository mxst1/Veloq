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
        let welcome = app.buttons["Open dashboard"]
        welcome.tap()
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: welcome)
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 8), .completed)
        XCTAssertTrue(app.buttons["Start drive"].waitForExistence(timeout: 8))

        // Exercise the actual URL scheme from the Home Screen, just as a
        // widget or another app does. The app-specific XCUIApplication.open
        // method on our hosted Xcode/iOS runtime opened Veloq at Home without
        // delivering the route; ask the system to resolve the URL instead.
        // Keeping this app installed and backgrounded preserves the isolated
        // logbook and avoids a fresh launch with default test arguments.
        func openLauncher(_ name: String) {
            XCUIDevice.shared.press(.home)
            XCUIDevice.shared.system.open(URL(string: "veloq://open/" + name)!)
        }

        openLauncher("drive")
        let start = app.buttons["Start recording"]
        for _ in 0..<4 where !start.isHittable { app.swipeUp() }
        XCTAssertTrue(start.waitForExistence(timeout: 8), "Drive launcher must reach the console")
        XCTAssertTrue(start.isEnabled)
        XCTAssertFalse(app.buttons["Pause"].exists)
        XCTAssertFalse(app.buttons["End drive"].exists)

        openLauncher("garage")
        XCTAssertTrue(app.buttons["Add first vehicle"].waitForExistence(timeout: 8), "Garage launcher must open the garage")

        openLauncher("history")
        XCTAssertTrue(app.staticTexts["No drives yet"].waitForExistence(timeout: 8), "History launcher must open the empty drive list")

        openLauncher("recaps")
        XCTAssertTrue(app.navigationBars["Driver record"].waitForExistence(timeout: 8), "Recaps launcher must open the driver record")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "recap-current-distance").firstMatch.waitForExistence(timeout: 8))
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "shortcut-recaps"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
