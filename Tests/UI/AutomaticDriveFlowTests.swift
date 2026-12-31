import XCTest

final class AutomaticDriveFlowTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }
    private func launch(_ fixture: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-isolated"] + (fixture ? ["-ui-auto-candidate-fixture"] : [])
        app.launch()
        let apple = app.buttons["Use Apple Maps instead"]
        XCTAssertTrue(apple.waitForExistence(timeout: 8))
        apple.tap()
        app.buttons["Open dashboard"].tap()
        return app
    }
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<12 {
            let frame = element.frame
            if element.exists && element.isHittable && frame.midY < app.frame.maxY - 70 && frame.midY > app.frame.minY + 70 { return }
            let above = element.exists && frame.height > 0 && frame.midY < app.frame.midY
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: above ? 0.35 : 0.72))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: above ? 0.60 : 0.46)),
                       withVelocity: .slow, thenHoldForDuration: 0.12)
        }
        XCTAssertTrue(element.isHittable)
    }
    func testOptInAndBatteryControlsStayDistinctFromSystemSensors() {
        let app = launch()
        app.buttons["Settings"].tap()
        let row = app.buttons["automatic-driving-settings"]
        reveal(row, in: app); row.tap()
        XCTAssertTrue(app.navigationBars["Automatic drives"].waitForExistence(timeout: 8))
        let toggle = app.switches["automatic-driving-toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 6))
        XCTAssertEqual(toggle.value as? String, "0")
        toggle.tap()
        XCTAssertTrue(app.buttons["Enable private detection"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        XCTAssertEqual(toggle.value as? String, "0")
        toggle.tap()
        app.buttons["Enable private detection"].tap()
        // Disposable UI logbooks never start real sensors.
        XCTAssertEqual(toggle.value as? String, "1")
        toggle.tap()
        XCTAssertEqual(toggle.value as? String, "0")
        let battery = app.switches["recording-battery-saver"]
        reveal(battery, in: app)
        XCTAssertEqual(battery.value as? String, "1")
        battery.tap()
        XCTAssertEqual(battery.value as? String, "0")
    }
    func testPassengerDraftCanBeDiscardedWithoutSavingToHistory() {
        let app = launch(true)
        app.tabBars.buttons["Drive"].tap()
        let discard = app.buttons["auto-drive-discard"]
        reveal(discard, in: app)
        discard.tap()
        let confirm = app.buttons["Discard detected trip"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        let start = app.buttons["Start recording"]
        reveal(start, in: app)
        XCTAssertTrue(start.exists)
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["No drives yet"].waitForExistence(timeout: 8))
    }
    func testDriverDraftRequiresExplicitReviewBeforeEnteringHistory() {
        let app = launch(true)
        app.tabBars.buttons["Drive"].tap()
        let save = app.buttons["auto-drive-save"]
        reveal(save, in: app); save.tap()
        XCTAssertTrue(app.buttons["Confirm driving and save"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(save.exists)
        reveal(save, in: app); save.tap()
        app.buttons["Confirm driving and save"].tap()
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.cells.firstMatch.waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["No drives yet"].exists)
    }
}
