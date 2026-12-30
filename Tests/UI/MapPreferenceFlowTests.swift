import XCTest

final class MapPreferenceFlowTests: XCTestCase {
    @MainActor
    func testPreferencesSurviveRelaunchAndResetInIsolatedStore() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-isolated"]
        app.launchEnvironment["VELOQ_TEST_ID"] = UUID().uuidString
        app.launch()
        app.buttons["Open dashboard"].tap()

        func reveal(_ element: XCUIElement) {
            for _ in 0..<5 where !element.isHittable { app.swipeUp() }
            XCTAssertTrue(element.isHittable)
        }
        func openSettings() {
            let button = app.buttons["Settings"]
            XCTAssertTrue(button.waitForExistence(timeout: 8))
            button.tap()
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8))
        }
        func expectValue(_ element: XCUIElement, _ expected: String, file: StaticString = #filePath, line: UInt = #line) {
            let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected), object: element)
            XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed,
                           "\(element.identifier) should read \(expected)", file: file, line: line)
        }

        let zoom = app.buttons["map-follow-distance"]
        let bold = app.switches["map-bold-route"]
        openSettings()
        reveal(zoom)
        zoom.tap()
        app.buttons["Wide"].tap()
        reveal(bold)
        expectValue(zoom, "Wide")
        expectValue(bold, "0")
        // On iOS a Form's accessibility switch spans the whole row, but UIKit
        // toggles only the trailing UISwitch. Tap the actual control, not the
        // inert blank space in the middle of the row.
        bold.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        expectValue(bold, "1")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 5))
        // Exercise the normal app lifecycle before restarting, rather than
        // killing it while a preference mutation/presentation is in flight.
        XCUIDevice.shared.press(.home)
        app.terminate()
        app.launch()
        openSettings()
        reveal(bold)
        expectValue(bold, "1")
        expectValue(zoom, "Wide")

        let reset = app.buttons["Reset dashboard settings"]
        reveal(reset)
        reset.tap()
        app.buttons["Reset settings"].tap()
        app.buttons["Done"].tap()
        openSettings()
        reveal(bold)
        expectValue(bold, "0")
        expectValue(zoom, "Standard")
    }
}
