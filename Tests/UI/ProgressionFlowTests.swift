import XCTest

final class ProgressionFlowTests: XCTestCase {
    @MainActor private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<8 where !element.isHittable {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.76)).press(forDuration: 0.05, thenDragTo:
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42)))
        }
        XCTAssertTrue(element.isHittable)
    }

    @MainActor private func openRecord(_ app: XCUIApplication) {
        let record = app.buttons["driver-record"]
        reveal(record, in: app)
        record.tap()
        XCTAssertTrue(app.navigationBars["Driver record"].waitForExistence(timeout: 8))
    }

    @MainActor private func find(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @MainActor func testLocalProgressionAcrossSavedTripsAndVehicles() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-isolated", "-ui-progression-fixture"]
        app.launchEnvironment["VELOQ_TEST_ID"] = UUID().uuidString
        app.launch()
        app.buttons["Use Apple Maps instead"].tap()
        app.buttons["Open dashboard"].tap()
        openRecord(app)

        let earned = find("progression-milestones", in: app)
        XCTAssertTrue(earned.waitForExistence(timeout: 8))
        XCTAssertEqual(earned.value as? String, "5 of 9")
        let trips = find("progression-lifetime-trips", in: app)
        reveal(trips, in: app)
        // The fixture includes a fifth stationary/no-distance record in History.
        // It must not inflate completed-trip counts or vehicle progress.
        XCTAssertEqual(trips.value as? String, "4")
        XCTAssertEqual(find("progression-lifetime-distance", in: app).value as? String, "38.0 km")
        let overviewShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        overviewShot.name = "progression-overview"
        overviewShot.lifetime = .keepAlways
        add(overviewShot)

        app.buttons["Recaps"].tap()
        XCTAssertTrue(find("recap-current-distance", in: app).waitForExistence(timeout: 8))
        let weekly = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        weekly.name = "progression-weekly-recap"
        weekly.lifetime = .keepAlways
        add(weekly)
        app.buttons["Month"].tap()
        XCTAssertEqual(find("recap-period-heading", in: app).label, "MONTH TO DATE")
        XCTAssertTrue(find("recap-period-range", in: app).waitForExistence(timeout: 8))
        // The fixture is relative to the current date, so the current-month
        // count can be zero at a real month boundary. At most four qualify.
        let count = find("recap-current-trips", in: app)
        XCTAssertTrue(count.waitForExistence(timeout: 8))
        XCTAssertTrue((0...4).contains(Int(count.value as? String ?? "") ?? -1))
        let monthly = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        monthly.name = "progression-monthly-recap"
        monthly.lifetime = .keepAlways
        add(monthly)

        app.buttons["Badges"].tap()
        let first = find("progression-achievement-first-outing", in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        XCTAssertTrue((first.value as? String ?? "").hasPrefix("Earned"))
        let collection = find("progression-achievement-five-outings", in: app)
        reveal(collection, in: app)
        XCTAssertTrue((collection.value as? String ?? "").hasPrefix("4 of 5"))
        let badgeShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        badgeShot.name = "progression-badges"
        badgeShot.lifetime = .keepAlways
        add(badgeShot)

        app.buttons["Vehicles"].tap()
        reveal(app.staticTexts["Weekend coupe"], in: app)
        reveal(app.staticTexts["Prior hatch"], in: app)
        reveal(app.staticTexts["Unassigned"], in: app)
        let unassigned = find("progression-unassigned", in: app)
        XCTAssertTrue(unassigned.exists)
        let vehicleShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        vehicleShot.name = "progression-vehicle-breakdown"
        vehicleShot.lifetime = .keepAlways
        add(vehicleShot)

        // Check the actual isolated store on relaunch: the synthetic data isn't
        // a UI-only mock and the fixture must not duplicate records on reopen.
        XCUIDevice.shared.press(.home)
        app.terminate()
        app.launch()
        openRecord(app)
        XCTAssertEqual(find("progression-milestones", in: app).value as? String, "5 of 9")
        reveal(trips, in: app)
        XCTAssertEqual(trips.value as? String, "4")
    }

    @MainActor func testEmptyProgressionRemainsBrowsableOffline() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-isolated"]
        app.launchEnvironment["VELOQ_TEST_ID"] = UUID().uuidString
        app.launch()
        app.buttons["Use Apple Maps instead"].tap()
        app.buttons["Open dashboard"].tap()
        openRecord(app)
        XCTAssertEqual(find("progression-milestones", in: app).value as? String, "0 of 9")
        app.buttons["Recaps"].tap()
        XCTAssertTrue(find("recap-current-distance", in: app).waitForExistence(timeout: 8))
        XCTAssertEqual(find("recap-current-trips", in: app).value as? String, "0")
        XCTAssertEqual(find("recap-current-distance", in: app).value as? String, "0.0 km")
        app.buttons["Month"].tap()
        XCTAssertTrue(find("recap-empty-period", in: app).waitForExistence(timeout: 8))
        XCTAssertEqual(find("recap-current-trips", in: app).value as? String, "0")
        app.buttons["Vehicles"].tap()
        XCTAssertTrue(app.staticTexts["No vehicles on record"].waitForExistence(timeout: 8))
        app.buttons["Badges"].tap()
        let first = find("progression-achievement-first-outing", in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        XCTAssertTrue((first.value as? String ?? "").hasPrefix("0 of 1"))
    }
}
