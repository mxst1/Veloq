import XCTest

final class DriveFlowTests: XCTestCase {
    func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    func testDriveAndInspectHistory() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-isolated", "-ui-replay"]
        app.launch()
        shot("01-welcome")
        app.buttons["Open dashboard"].tap()
        shot("02-home")
        app.buttons["Start drive"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 8))
        let speed = app.descendants(matching: .any)["speed-instrument"]
        let moving = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value BEGINSWITH '45 '"), object: speed)
        XCTAssertEqual(XCTWaiter.wait(for: [moving], timeout: 35), .completed)
        shot("03-cockpit")
        app.buttons["Pause"].tap()
        app.buttons["Resume"].tap()
        app.buttons["End drive"].tap()
        app.buttons["Save and end drive"].tap()
        app.tabBars.buttons["History"].tap()
        let row = app.cells.firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        row.tap()
        XCTAssertTrue(app.navigationBars["Drive record"].waitForExistence(timeout: 8))
        shot("04-history-detail")
        app.tabBars.buttons["Garage"].tap()
        app.buttons["Add first vehicle"].tap()
        app.textFields["Nickname"].tap()
        app.textFields["Nickname"].typeText("Weekend coupe")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Weekend coupe"].waitForExistence(timeout: 8))
        shot("05-garage")
    }

    func testRecoverBackgroundedSession() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-isolated", "-ui-replay"]
        app.launchEnvironment["VELOQ_TEST_ID"] = UUID().uuidString
        app.launch()
        app.buttons["Open dashboard"].tap()
        app.buttons["Start drive"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 8))
        XCUIDevice.shared.press(.home)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Recovered at'")).firstMatch.exists)
        app.buttons["Resume"].tap()
        app.buttons["End drive"].tap()
        app.buttons["Save and end drive"].tap()
        app.tabBars.buttons["History"].tap()
        XCTAssertEqual(app.cells.count, 1)
    }

    func testThemesEmptyStatesAndSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-isolated", "-AppleInterfaceStyle", "Light"]
        app.launch()
        app.buttons["Pure"].tap()
        app.buttons["Imperial"].tap()
        app.buttons["Open dashboard"].tap()
        shot("06-pure-dashboard")
        app.buttons["Settings"].tap()
        shot("07-settings")
        app.buttons["Theme"].tap()
        app.buttons["Pulse"].tap()
        app.buttons["Done"].tap()
        shot("08-pulse-dashboard")
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["No drives yet"].exists)
        app.buttons["Filter drives"].tap()
        shot("09-filters")
        app.buttons["Done"].tap()
        app.tabBars.buttons["Garage"].tap()
        XCTAssertTrue(app.buttons["Add first vehicle"].exists)
    }

    func testDeniedLocationKeepsDriveUnstarted() {
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .location)
        app.launchArguments = ["-ui-isolated"]
        app.launch()
        app.buttons["Open dashboard"].tap()
        app.buttons["Start drive"].tap()
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deny = system.alerts.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Allow' AND label BEGINSWITH[c] 'Don'")).firstMatch
        XCTAssertTrue(deny.waitForExistence(timeout: 12))
        deny.tap()
        XCTAssertTrue(app.alerts["Location access needed"].waitForExistence(timeout: 8))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Start recording"].exists)
        XCTAssertFalse(app.buttons["Pause"].exists)
    }

    func testCoreLocationFixReachesHistory() throws {
        // Supply an actual Simulator location via simctl or Xcode's location menu.
        // This test uses CLLocationManager, separate from the Debug replay source.
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .location)
        app.launchArguments = ["-ui-isolated"]
        app.launch()
        app.buttons["Open dashboard"].tap()
        app.buttons["Start drive"].tap()
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = system.alerts.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'While Using'")).firstMatch
        XCTAssertTrue(allow.waitForExistence(timeout: 12))
        allow.tap()
        let accuracy = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH '±'")).firstMatch
        XCTAssertTrue(accuracy.waitForExistence(timeout: 20), "Set a location on the simulator before running the scheme tests.")
        app.buttons["End drive"].tap()
        app.buttons["Save and end drive"].tap()
        app.tabBars.buttons["History"].tap()
        app.cells.firstMatch.tap()
        XCTAssertTrue(app.sliders["Selected sample"].waitForExistence(timeout: 8))
    }
}
