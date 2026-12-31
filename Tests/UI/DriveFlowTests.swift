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
    private func openAppleDashboard(_ app: XCUIApplication) {
        // Keep these existing flows on Apple Maps. Only the dedicated
        // custom-map UI test uses MapLibre's deterministic local fixture.
        let apple = app.buttons["Use Apple Maps instead"]
        XCTAssertTrue(apple.waitForExistence(timeout: 8))
        apple.tap()
        app.buttons["Open dashboard"].tap()
    }
    func testDriveAndInspectHistory() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-isolated", "-ui-replay"]
        app.launch()
        shot("01-welcome")
        openAppleDashboard(app)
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
        let timeline = app.sliders["Selected sample"]
        for _ in 0..<6 where !timeline.isHittable {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.76)).press(forDuration: 0.05, thenDragTo:
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.40)))
        }
        XCTAssertTrue(timeline.isHittable)
        XCTAssertTrue(timeline.isEnabled)
        shot("04-history-detail")
        let driveActions = app.buttons["drive-actions"]
        XCTAssertTrue(driveActions.waitForExistence(timeout: 8))
        driveActions.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        app.buttons["Edit title and notes"].tap()
        XCTAssertTrue(app.textFields["Title"].waitForExistence(timeout: 8))
        app.textFields["Title"].tap()
        app.textFields["Title"].typeText("Morning loop")
        app.buttons["Save"].tap()
        let renamed = app.staticTexts["Morning loop"]
        for _ in 0..<6 where !renamed.isHittable {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.40)).press(forDuration: 0.05, thenDragTo:
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.76)))
        }
        XCTAssertTrue(renamed.isHittable)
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
        openAppleDashboard(app)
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
        // Keep onboarding controls reachable on compact phones even with the
        // persistent map provider disclosure above Open dashboard.
        let imperial = app.buttons["Imperial"]
        for _ in 0..<4 where !imperial.isHittable { app.swipeUp() }
        XCTAssertTrue(imperial.isHittable)
        imperial.tap()
        let pure = app.buttons["Pure"]
        for _ in 0..<4 where !pure.isHittable { app.swipeUp() }
        XCTAssertTrue(pure.isHittable)
        pure.tap()
        openAppleDashboard(app)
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
        // This isolated recorder can persist the preference but cannot create
        // an ActivityKit card. Default must be OFF and both directions work.
        let liveCard = app.switches["drive-live-activity-toggle"]
        for _ in 0..<12 where !liveCard.isHittable {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.77)).press(forDuration: 0.05, thenDragTo:
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.40)))
        }
        XCTAssertTrue(liveCard.isHittable, "Live Activity opt-in must be reachable in Settings.")
        XCTAssertEqual(liveCard.value as? String, "0")
        liveCard.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let on = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "1"), object: liveCard)
        XCTAssertEqual(XCTWaiter.wait(for: [on], timeout: 5), .completed)
        liveCard.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let off = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "0"), object: liveCard)
        XCTAssertEqual(XCTWaiter.wait(for: [off], timeout: 5), .completed)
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
        openAppleDashboard(app)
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

    @MainActor func testGarageCollectionServiceHistoryAndSelection() {
        let app=XCUIApplication()
        app.launchArguments=["-ui-isolated","-ui-garage-fixture"]
        app.launchEnvironment["VELOQ_TEST_ID"]=UUID().uuidString
        app.launch();openAppleDashboard(app)
        app.tabBars.buttons["Garage"].tap()
        XCTAssertTrue(app.staticTexts["Nightshift"].waitForExistence(timeout:8))
        shot("garage-collection")
        func garageElement(_ id:String)->XCUIElement { app.descendants(matching:.any).matching(identifier:id).firstMatch }
        func reveal(_ element:XCUIElement,down:Bool=true,interactive:Bool=false){
            // Static combined accessibility elements may not be hittable;
            // use their visible frame. Short drags avoid skipping lazy rows.
            let area=app.frame.insetBy(dx:0,dy:100)
            func visible()->Bool {
                element.exists && (interactive ? element.isHittable : area.intersects(element.frame))
            }
            for _ in 0..<14 {
                if visible(){return}
                let start=app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:down ? 0.73 : 0.40))
                let end=app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:down ? 0.40 : 0.73))
                start.press(forDuration:0.05,thenDragTo:end)
            }
            XCTAssertTrue(visible(),"Could not reveal \(element.debugDescription)")
        }
        func open(_ name:String){
            let row=garageElement("garage-open-\(name)");reveal(row,interactive:true);XCTAssertTrue(row.isHittable);row.tap()
            XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout:8))
        }
        open("Nightshift")
        XCTAssertTrue(garageElement("garage-selected-active").exists)
        shot("garage-vehicle-overview")
        let recorded=garageElement("garage-recorded-distance");reveal(recorded);XCTAssertTrue(recorded.exists)
        XCTAssertTrue(recorded.label.contains("69.5"))
        let odometer=garageElement("garage-manual-odometer");reveal(odometer);XCTAssertTrue(odometer.exists)
        shot("garage-recorded-versus-odometer")
        let wheels=app.staticTexts["18 inch"];reveal(wheels);XCTAssertTrue(wheels.exists)
        shot("garage-build-sheet")
        app.segmentedControls.buttons["Service"].tap()
        let oil=app.staticTexts["Oil and filter"];reveal(oil);XCTAssertTrue(oil.exists)
        shot("garage-service-book")
        let add=garageElement("garage-add-service");reveal(add,down:false,interactive:true);XCTAssertTrue(add.isHittable);add.tap()
        XCTAssertTrue(app.navigationBars["Service entry"].waitForExistence(timeout:8))
        let title=app.textFields["garage-service-title"];title.tap();title.typeText("Tire rotation")
        app.navigationBars["Service entry"].buttons["Save"].tap()
        let rotation=app.staticTexts["Tire rotation"];reveal(rotation);XCTAssertTrue(rotation.waitForExistence(timeout:8))
        shot("garage-new-service-entry")
        app.segmentedControls.buttons["History"].tap()
        let outing=app.descendants(matching:.any).matching(NSPredicate(format:"label CONTAINS %@","Fixture outing 1")).firstMatch
        reveal(outing);XCTAssertTrue(outing.exists)
        shot("garage-vehicle-history")
        // Reopen the same isolated temporary database; the fixture must not reseed it.
        app.terminate();app.launch();app.tabBars.buttons["Garage"].tap()
        open("Nightshift");app.segmentedControls.buttons["Service"].tap()
        reveal(rotation);XCTAssertTrue(rotation.exists)
        app.navigationBars["Nightshift"].buttons.element(boundBy:0).tap()
        open("Weekender")
        let select=garageElement("garage-select-active");reveal(select,interactive:true);XCTAssertTrue(select.isHittable);select.tap()
        XCTAssertTrue(garageElement("garage-selected-active").waitForExistence(timeout:5))
        app.navigationBars["Weekender"].buttons.element(boundBy:0).tap()
        open("Nightshift")
        let edit=garageElement("garage-edit");reveal(edit,down:false,interactive:true);XCTAssertTrue(edit.isHittable);edit.tap()
        XCTAssertTrue(app.navigationBars["Vehicle details"].waitForExistence(timeout:8))
        let nickname=app.textFields["Nickname"];nickname.tap();nickname.typeText(" GT")
        app.navigationBars["Vehicle details"].buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["Nightshift GT"].waitForExistence(timeout:8))
        XCTAssertTrue(garageElement("garage-select-active").exists,"Editing another vehicle must not change the active selection.")
    }

    // Actual Core Location delivery and persistence are tested separately by
    // scripts/receiver-simulation.py; XCTest on hosted simulators has failed
    // to deliver system location overrides to the app. This suite maintains
    // permission and history-control coverage without injected native fixes.

    @MainActor func testGaragePhotoPresentationAndPaintPersistence() {
        let app=XCUIApplication()
        app.launchArguments=["-ui-isolated","-ui-garage-fixture","-ui-garage-photo-fixture"]
        app.launchEnvironment["VELOQ_TEST_ID"]=UUID().uuidString
        app.launch();openAppleDashboard(app)
        app.tabBars.buttons["Garage"].tap()
        func element(_ id:String)->XCUIElement {
            app.descendants(matching:.any).matching(identifier:id).firstMatch
        }
        func reveal(_ item:XCUIElement,down:Bool=true) {
            // Fully visible midpoint, bounded slow drags avoid overshooting a lazy Form row.
            let area=app.frame.insetBy(dx:0,dy:105)
            func visible()->Bool {
                item.exists && item.isHittable &&
                    item.frame.midY>=area.minY+12 && item.frame.midY<=area.maxY-12
            }
            for _ in 0..<18 {
                if visible(){return}
                let a=app.coordinate(withNormalizedOffset:CGVector(dx:0.08,dy:down ? 0.70:0.46))
                let b=app.coordinate(withNormalizedOffset:CGVector(dx:0.08,dy:down ? 0.46:0.70))
                a.press(forDuration:0.05,thenDragTo:b,withVelocity:.slow,thenHoldForDuration:0.08)
            }
            XCTAssertTrue(visible(),"Could not reveal \(item.debugDescription)")
        }
        func openNightshift() {
            let open=element("garage-open-Nightshift")
            XCTAssertTrue(open.waitForExistence(timeout:8));reveal(open);open.tap()
            XCTAssertTrue(app.navigationBars["Nightshift"].waitForExistence(timeout:8))
        }
        func openEdit() {
            let edit=element("garage-edit");reveal(edit,down:false);edit.tap()
            XCTAssertTrue(app.navigationBars["Vehicle details"].waitForExistence(timeout:8))
        }
        func finishEdit() {
            app.navigationBars["Vehicle details"].buttons["Save"].tap()
            XCTAssertTrue(app.navigationBars["Nightshift"].waitForExistence(timeout:8))
        }
        openNightshift()
        let viewPhoto=element("garage-view-photo");reveal(viewPhoto);viewPhoto.tap()
        XCTAssertTrue(app.navigationBars["Vehicle photo"].waitForExistence(timeout:8))
        XCTAssertTrue(element("garage-full-photo").exists)
        shot("garage-full-local-photo")
        app.navigationBars["Vehicle photo"].buttons["Done"].tap()
        openEdit()
        let fill=app.segmentedControls.buttons["Fill frame"]
        let fit=app.segmentedControls.buttons["Fit photo"]
        reveal(fit);XCTAssertTrue(fill.isSelected);fit.tap()
        XCTAssertTrue(fit.isSelected)
        shot("garage-fit-photo")
        let paint=element("garage-paint-Copper");reveal(paint);paint.tap()
        let name=element("garage-paint-name")
        reveal(name,down:false);XCTAssertEqual(name.value as? String,"Copper")
        finishEdit()
        // Relaunch isolated database, proving the display choice and color persisted.
        app.terminate();app.launch();app.tabBars.buttons["Garage"].tap();openNightshift()
        openEdit();reveal(fit);XCTAssertTrue(fit.isSelected)
        reveal(name);XCTAssertEqual(name.value as? String,"Copper")
        let remove=element("garage-remove-photo");reveal(remove,down:false);remove.tap()
        let removed=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:fit)
        XCTAssertEqual(XCTWaiter.wait(for:[removed],timeout:5),.completed)
        finishEdit()
        XCTAssertEqual(element("garage-view-photo").label,"Add photo")
    }
}
