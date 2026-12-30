import XCTest

final class SocialPrivacyUITests: XCTestCase {
    @MainActor func testOptionalCrewDoesNotRequireNetworkOrBlockGarage() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-isolated"]
        app.launchEnvironment["VELOQ_TEST_ID"] = UUID().uuidString
        app.launch()
        app.buttons["Open dashboard"].tap()
        app.tabBars.buttons["Social"].tap()
        XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"crew-offline-test").firstMatch.waitForExistence(timeout:8))
        XCTAssertFalse(app.buttons["Share my live location"].exists)
        app.tabBars.buttons["Garage"].tap()
        XCTAssertTrue(app.buttons["Add first vehicle"].waitForExistence(timeout:8))
    }
}

