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
        // A lazy SwiftUI Form does not expose an off-screen row until it is
        // materialized. Accessing frame before exists raises an XCTest failure,
        // and isHittable can still be true for a partially clipped control.
        let settingsBar = app.navigationBars["Settings"]
        let automaticBar = app.navigationBars["Automatic drives"]
        let formBar = automaticBar.exists ? automaticBar : settingsBar
        let inForm = formBar.exists
        let tabs = app.tabBars.firstMatch
        let top = inForm ? max(app.frame.minY + 70, formBar.frame.maxY + 4) : app.frame.minY + 70
        let bottom = !inForm && tabs.exists && tabs.isHittable
            ? min(app.frame.maxY - 45, tabs.frame.minY - 4) : app.frame.maxY - 45
        func fullyVisible() -> Bool {
            guard element.exists && element.isHittable else { return false }
            let frame = element.frame
            return !frame.isEmpty && frame.minY >= top && frame.maxY <= bottom
        }
        for attempt in 0..<24 {
            if fullyVisible() { return }
            let dragUp: Bool
            if element.exists && !element.frame.isEmpty {
                dragUp = element.frame.midY >= (top + bottom) / 2
            } else {
                dragUp = attempt < 12
            }
            let x = inForm ? 0.48 : 0.04
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: dragUp ? 0.71 : 0.53))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: dragUp ? 0.53 : 0.71))
            start.press(forDuration: 0.10, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.12)
        }
        XCTAssertTrue(fullyVisible(), "Required control must be fully visible before tapping.")
    }
    private func expectValue(_ element: XCUIElement, _ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed, file: file, line: line)
    }
    private func tapSwitch(_ element: XCUIElement, in app: XCUIApplication) {
        reveal(element, in: app)
        // Form switches have a row-wide accessibility frame, but the native
        // switch itself is at its trailing edge.
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
    }
    func testOptInAndBatteryControlsStayDistinctFromSystemSensors() {
        let app = launch()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8))
        let row = app.buttons["automatic-driving-settings"]
        reveal(row, in: app); row.tap()
        XCTAssertTrue(app.navigationBars["Automatic drives"].waitForExistence(timeout: 8))
        let toggle = app.switches["automatic-driving-toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 6))
        expectValue(toggle, "0")
        tapSwitch(toggle, in: app)
        let enable = app.buttons["Enable private detection"]
        XCTAssertTrue(enable.waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        expectValue(toggle, "0")
        tapSwitch(toggle, in: app)
        XCTAssertTrue(enable.waitForExistence(timeout: 5))
        enable.tap()
        // Disposable UI logbooks never start real sensors.
        expectValue(toggle, "1")
        tapSwitch(toggle, in: app)
        expectValue(toggle, "0")
        let battery = app.switches["recording-battery-saver"]
        reveal(battery, in: app)
        expectValue(battery, "1")
        tapSwitch(battery, in: app)
        expectValue(battery, "0")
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
