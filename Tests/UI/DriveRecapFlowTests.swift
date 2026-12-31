import XCTest

final class DriveRecapFlowTests: XCTestCase {
    @MainActor
    func testPrivateSharePreviewAndSavedTimelineAfterRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-isolated", "-ui-replay"]
        app.launchEnvironment["VELOQ_TEST_ID"] = UUID().uuidString
        app.launch()
        app.buttons["Use Apple Maps instead"].tap()
        app.buttons["Open dashboard"].tap()

        func reveal(_ element: XCUIElement, down: Bool = true) {
            for _ in 0..<8 where !element.isHittable {
                // Use a margin to avoid panning the saved native map itself.
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: down ? 0.74 : 0.38))
                    .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset:
                        CGVector(dx: 0.03, dy: down ? 0.38 : 0.74)))
            }
            XCTAssertTrue(element.isHittable, "\(element.identifier) must be accessible by scrolling")
        }
        func expectCard(_ text: String) {
            let card = app.descendants(matching: .any)["recap-share-card"].firstMatch
            let predicate = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", text), object: card)
            XCTAssertEqual(XCTWaiter.wait(for: [predicate], timeout: 8), .completed)
        }
        func shot(_ name: String) {
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        func openSavedDrive() {
            app.tabBars.buttons["History"].tap()
            let row = app.cells.firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 8))
            XCTAssertEqual(app.cells.count, 1)
            row.tap()
            XCTAssertTrue(app.navigationBars["Drive record"].waitForExistence(timeout: 8))
        }

        app.tabBars.buttons["Garage"].tap()
        app.buttons["Add first vehicle"].tap()
        app.textFields["Nickname"].tap()
        app.textFields["Nickname"].typeText("Private garage name")
        app.buttons["Save"].tap()
        app.tabBars.buttons["Home"].tap()
        app.buttons["Start drive"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 8))
        let speed = app.descendants(matching: .any)["speed-instrument"]
        let measured = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value BEGINSWITH '45 '"), object: speed)
        XCTAssertEqual(XCTWaiter.wait(for: [measured], timeout: 35), .completed)
        app.buttons["End drive"].tap()
        app.buttons["Save and end drive"].tap()
        openSavedDrive()
        XCTAssertTrue(app.staticTexts["Private garage name"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any)["share-drive-recap"].firstMatch.isHittable)
        shot("recap-summary")

        app.buttons["share-drive-recap"].tap()
        XCTAssertTrue(app.navigationBars["Share recap"].waitForExistence(timeout: 8))
        let card = app.descendants(matching: .any)["recap-share-card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        expectCard("Date hidden"); expectCard("Vehicle hidden"); expectCard("Route hidden")
        XCTAssertTrue(app.buttons["recap-share-image"].isEnabled)
        XCTAssertFalse(card.label.contains("Private garage name"))
        shot("recap-share-private-default")

        let date = app.switches["share-include-date"], vehicle = app.switches["share-include-vehicle"]
        let route = app.switches["share-include-route"]
        for toggle in [date, vehicle, route] {
            reveal(toggle)
            XCTAssertEqual(toggle.value as? String, "0")
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
            let on = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: toggle)
            XCTAssertEqual(XCTWaiter.wait(for: [on], timeout: 5), .completed)
        }
        reveal(card, down: false)
        expectCard("Date included"); expectCard("Vehicle included"); expectCard("Route outline included")
        XCTAssertTrue(app.buttons["recap-share-image"].isEnabled)
        shot("recap-share-opted-in")
        // Nothing is sent to an outside app or destination during this test.
        app.buttons["Done"].tap()
        app.buttons["share-drive-recap"].tap()
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        expectCard("Date hidden"); expectCard("Vehicle hidden"); expectCard("Route hidden")
        app.buttons["Done"].tap()

        let timeline = app.sliders["Selected sample"]
        reveal(timeline)
        XCTAssertTrue(timeline.isEnabled)
        timeline.adjust(toNormalizedSliderPosition: 1)
        shot("recap-saved-timeline")
        XCUIDevice.shared.press(.home)
        app.terminate()
        app.launch()
        openSavedDrive()
        XCTAssertTrue(app.staticTexts["Private garage name"].waitForExistence(timeout: 8))
        reveal(timeline)
        XCTAssertTrue(timeline.isEnabled, "Saved telemetry must survive app relaunch")
    }
}
