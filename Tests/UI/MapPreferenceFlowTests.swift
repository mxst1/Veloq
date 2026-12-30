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
        }

        let zoom = app.buttons["map-follow-distance"]
        let bold = app.switches["map-bold-route"]
        openSettings()
        reveal(zoom)
        zoom.tap()
        app.buttons["Wide"].tap()
        reveal(bold)
        XCTAssertEqual(bold.value as? String, "0")
        bold.tap()
        XCTAssertEqual(bold.value as? String, "1")
        app.buttons["Done"].tap()
        app.terminate()
        app.launch()
        openSettings()
        reveal(bold)
        XCTAssertEqual(bold.value as? String, "1")
        XCTAssertTrue((zoom.value as? String ?? zoom.label).contains("Wide"))

        let reset = app.buttons["Reset dashboard settings"]
        reveal(reset)
        reset.tap()
        app.buttons["Reset settings"].tap()
        app.buttons["Done"].tap()
        openSettings()
        reveal(bold)
        XCTAssertEqual(bold.value as? String, "0")
        XCTAssertTrue((zoom.value as? String ?? zoom.label).contains("Standard"))
    }
}
