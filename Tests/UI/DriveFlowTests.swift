import XCTest

final class DriveFlowTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }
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
        let driveActions = app.buttons["drive-actions"]
        XCTAssertTrue(driveActions.waitForExistence(timeout: 8))
        driveActions.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        app.buttons["Edit title and notes"].tap()
        XCTAssertTrue(app.textFields["Title"].waitForExistence(timeout: 8))
        app.textFields["Title"].tap()
        app.textFields["Title"].typeText("Morning loop")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Morning loop"].waitForExistence(timeout: 8))
        app.tabBars.buttons["Garage"].tap()
        app.buttons["Add first vehicle"].tap()
        XCTAssertTrue(app.navigationBars["Vehicle details"].waitForExistence(timeout: 8))
        shot("10-vehicle-editor")
        app.textFields["Nickname"].tap()
        app.textFields["Nickname"].typeText("Weekend coupe")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Weekend coupe"].waitForExistence(timeout: 8))
        shot("05-garage")
        app.tabBars.buttons["Home"].tap()
        let record = app.buttons["driver-record"]
        // The short Home viewport can leave this control below the last outing.
        for _ in 0..<4 where !record.isHittable { app.swipeUp() }
        XCTAssertTrue(record.isHittable, "Driver record must be reachable from Home.")
        record.tap()
        XCTAssertTrue(app.navigationBars["Driver record"].waitForExistence(timeout: 8))
        shot("11-driver-record")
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
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8))
        shot("07-settings")
        app.buttons["Telemetry widgets"].tap()
        XCTAssertTrue(app.navigationBars["Widgets"].waitForExistence(timeout: 8))
        shot("12-widgets")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["Theme"].tap()
        app.buttons["Pulse"].tap()
        app.buttons["Done"].tap()
        shot("08-pulse-dashboard")
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["No drives yet"].exists)
        app.buttons["Filter drives"].tap()
        XCTAssertTrue(app.navigationBars["Filter drives"].waitForExistence(timeout: 8))
        shot("09-filters")
        app.buttons["Done"].tap()
        app.tabBars.buttons["Garage"].tap()
        XCTAssertTrue(app.buttons["Add first vehicle"].exists)
    }

    func testDeniedLocationKeepsDriveUnstarted() {
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .location)
        app.launchArguments = ["-ui-isolated"]
        app.launchEnvironment["VELOQ_TEST_ID"] = UUID().uuidString
        app.launch()
        app.buttons["Open dashboard"].tap()
        app.buttons["Start drive"].tap()
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deny = system.alerts.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Allow' AND label BEGINSWITH[c] 'Don'")).firstMatch
        XCTAssertTrue(deny.waitForExistence(timeout: 12))
        deny.tap()
        let deniedAlert = app.alerts["Location access needed"]
        XCTAssertTrue(deniedAlert.waitForExistence(timeout: 8))
        deniedAlert.buttons["Cancel"].tap()
        let standby = app.buttons["Start recording"]
        XCTAssertTrue(standby.waitForExistence(timeout: 8))
        XCTAssertTrue(standby.isEnabled)
        XCTAssertFalse(app.buttons["Pause"].exists)
        XCTAssertFalse(app.buttons["End drive"].exists)
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["No drives yet"].waitForExistence(timeout: 8))
        // No latent drive may survive a denied authorization or appear on relaunch.
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["Start drive"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Return to drive"].exists)
        app.buttons["Start drive"].tap()
        XCTAssertTrue(deniedAlert.waitForExistence(timeout: 8), "Location must still be denied after relaunch.")
        deniedAlert.buttons["Cancel"].tap()
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["No drives yet"].waitForExistence(timeout: 8))
    }

    @MainActor
    func testCoreLocationFixReachesHistory() throws {
        // The Mac runner watches a flag in *this test runner's* temporary
        // container, then starts an actual CoreSimulator location route. Do
        // not set XCUIDevice.location: it may reset the host route and has
        // failed to deliver CLLocation callbacks on our CI runtime.
        let app = XCUIApplication()
        let ready = FileManager.default.temporaryDirectory.appendingPathComponent("veloq-receiver-ready")
        defer { try? FileManager.default.removeItem(at: ready) }
        app.resetAuthorizationStatus(for: .location)
        app.launchArguments = ["-ui-isolated", "-ui-receiver-log"]
        app.launch()
        app.buttons["Open dashboard"].tap()
        app.buttons["Start drive"].tap()
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = system.alerts.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'While Using'")).firstMatch
        guard allow.waitForExistence(timeout: 12) else {
            XCTFail("Expected the real Core Location permission prompt."); return
        }
        allow.tap()
        guard app.buttons["Pause"].waitForExistence(timeout: 12) else {
            XCTFail("Recording should have started after permission."); return
        }
        try Data().write(to: ready, options: .atomic)
        guard app.descendants(matching: .any)["gps-fix"].waitForExistence(timeout: 45) else {
            shot("receiver-no-fresh-fix")
            XCTFail("Expected a fresh Core Location fix. Run through scripts/ios-check.sh for host route simulation."); return
        }
        let speed = app.descendants(matching: .any)["speed-instrument"]
        let cruising = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value MATCHES '7[0-4] km/h'"), object: speed)
        guard XCTWaiter.wait(for: [cruising], timeout: 18) == .completed else {
            shot("receiver-speed-unavailable")
            XCTFail("Expected 72 km/h on the 20 m/s CoreSimulator route."); return
        }
        shot("receiver-live-speed")
        app.buttons["End drive"].tap()
        app.buttons["Save and end drive"].tap()
        app.tabBars.buttons["History"].tap()
        let row = app.cells.firstMatch
        guard row.waitForExistence(timeout: 8) else {
            XCTFail("Expected a saved native receiver drive."); return
        }
        row.tap()
        let timeline = app.sliders["Selected sample"]
        guard timeline.waitForExistence(timeout: 8) else {
            XCTFail("Expected a native receiver route in history."); return
        }
        XCTAssertTrue(timeline.isEnabled)
        shot("receiver-history-route")
    }
}
