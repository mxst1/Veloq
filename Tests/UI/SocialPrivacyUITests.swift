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

    @MainActor func testHostedEmailAndProfileSetupScreensWithoutNetwork() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-isolated","-ui-hosted-auth-fixture"]
        app.launchEnvironment["VELOQ_TEST_ID"] = UUID().uuidString
        app.launch()
        app.buttons["Open dashboard"].tap()
        app.tabBars.buttons["Social"].tap()
        app.buttons["Sign in"].tap()
        XCTAssertTrue(app.textFields["crew-auth-email"].waitForExistence(timeout:8))
        XCTAssertTrue(app.staticTexts["crew-invite-only-note"].exists)
        XCTAssertFalse(app.segmentedControls.buttons["Create account"].exists)
        XCTAssertFalse(app.buttons["Create account"].exists)
        screenshot(app,"Crew-hosted-invite-only")
        app.terminate()
        app.launchArguments = ["-ui-isolated","-ui-hosted-auth-fixture","-ui-hosted-signup-fixture"]
        app.launchEnvironment["VELOQ_TEST_ID"] = UUID().uuidString
        app.launch()
        app.buttons["Open dashboard"].tap()
        app.tabBars.buttons["Social"].tap()
        app.buttons["Sign in or create account"].tap()
        XCTAssertTrue(app.textFields["crew-auth-email"].waitForExistence(timeout:8))
        XCTAssertFalse(app.textFields["crew-profile-handle"].exists)
        let create = app.segmentedControls.buttons["Create account"]
        XCTAssertTrue(create.waitForExistence(timeout:5)); create.tap()
        let confirmation = app.staticTexts.containing(NSPredicate(format:"label CONTAINS %@","Confirm your email")).firstMatch
        XCTAssertTrue(confirmation.waitForExistence(timeout:5))
        screenshot(app,"Crew-hosted-signup")
        app.terminate()
        app.launchArguments = ["-ui-isolated","-ui-hosted-auth-fixture","-ui-hosted-profile-fixture"]
        app.launchEnvironment["VELOQ_TEST_ID"] = UUID().uuidString
        app.launch()
        app.buttons["Open dashboard"].tap()
        app.tabBars.buttons["Social"].tap()
        app.buttons["Complete your profile"].tap()
        XCTAssertTrue(app.textFields["crew-profile-handle"].waitForExistence(timeout:8))
        XCTAssertTrue(app.textFields["Display name"].exists)
        XCTAssertFalse(app.textFields["crew-auth-email"].exists)
        XCTAssertFalse(app.buttons["Create profile"].isEnabled)
        screenshot(app,"Crew-hosted-profile")
    }

    /// A network-isolated signed-in fixture checks the real SwiftUI views and
    /// consent flow. Server membership/authorization are exercised separately.
    @MainActor func testCrewProfileGarageAndGroupDriveConsent() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-isolated", "-ui-crew-fixture", "-ui-progression-fixture"]
        app.launchEnvironment["VELOQ_TEST_ID"] = UUID().uuidString
        app.launch()
        app.buttons["Open dashboard"].tap()
        app.tabBars.buttons["Social"].tap()
        XCTAssertTrue(app.staticTexts["Sunday cruise"].waitForExistence(timeout:8))
        let status = app.descendants(matching:.any).matching(identifier:"crew-sharing-status").firstMatch
        XCTAssertTrue(status.waitForExistence(timeout:8))
        XCTAssertTrue(status.label.contains("off"))
        screenshot(app,"Crew-home")
        let share = app.buttons["Share my live location"]
        reveal(share,in:app,down:true)
        XCTAssertTrue(share.isHittable)
        share.tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout:5))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(status.label.contains("off"))
        let emptyMap = app.descendants(matching:.any).matching(identifier:"crew-map-empty").firstMatch
        reveal(emptyMap,in:app,down:true)
        XCTAssertTrue(emptyMap.exists)
        screenshot(app,"Crew-private-map")

        reveal(app.buttons["Friends"],in:app,down:false)
        app.buttons["Friends"].tap()
        let friend = app.descendants(matching:.any).matching(identifier:"crew-friend-jordan").firstMatch
        reveal(friend,in:app,down:true)
        XCTAssertTrue(friend.waitForExistence(timeout:8))
        friend.tap()
        XCTAssertTrue(app.staticTexts["Weekend roadster"].waitForExistence(timeout:8))
        XCTAssertTrue(app.staticTexts["Mazda MX-5"].exists)
        screenshot(app,"Crew-friend-profile")
        app.navigationBars["Driver profile"].buttons.element(boundBy:0).tap()
        let done = app.navigationBars["Friends"].buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout:8)); done.tap()

        let garage = app.buttons["Shared garage"]
        XCTAssertTrue(garage.waitForExistence(timeout:8))
        reveal(garage,in:app,down:false)
        XCTAssertTrue(garage.isHittable, "The shared garage action must be reachable from Crew.")
        garage.tap()
        XCTAssertTrue(app.navigationBars["Shared garage"].waitForExistence(timeout:8), "Tapping the shared garage tile must open its sheet.")
        let car = app.descendants(matching:.any).matching(identifier:"crew-garage-Weekend coupe").firstMatch
        reveal(car,in:app,down:true)
        XCTAssertTrue(car.waitForExistence(timeout:8))
        car.tap()
        XCTAssertTrue(app.textFields["crew-garage-label"].waitForExistence(timeout:8))
        let review = app.buttons["Review and publish"]
        reveal(review,in:app,down:true)
        XCTAssertTrue(review.isHittable)
        screenshot(app,"Crew-garage-review")
        review.tap()
        XCTAssertTrue(app.buttons["Publish to friends"].waitForExistence(timeout:5))
        app.buttons["Cancel"].tap()
        // Never exercise a mutation against the fixture's nonexistent service.
        XCTAssertTrue(review.exists)
        app.navigationBars["Publish vehicle"].buttons.element(boundBy:0).tap()
        XCTAssertTrue(car.waitForExistence(timeout:5))
        XCTAssertEqual(car.value as? String,"Private")
    }

    @MainActor private func screenshot(_ app: XCUIApplication,_ name: String) {
        let attachment = XCTAttachment(screenshot:app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
    @MainActor private func reveal(_ element: XCUIElement, in app: XCUIApplication, down: Bool) {
        for _ in 0..<5 {
            if element.exists && element.isHittable { return }
            if down { app.swipeUp() } else { app.swipeDown() }
        }
    }
}

