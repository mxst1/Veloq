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
            // A clipped Form row can report hittable even with its midpoint
            // outside the window. Tiny, slow drags avoid skipping a row
            // on compact screens; if it has already passed, scroll back.
            let top = app.navigationBars["Settings"].frame.maxY + 4
            let bottom = app.frame.maxY - 45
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
                    // Search toward the bottom, then back up in case the
                    // lazy Form has removed a row that was scrolled past.
                    dragUp = attempt < 12
                }
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.48, dy: dragUp ? 0.71 : 0.53))
                let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.48, dy: dragUp ? 0.53 : 0.71))
                start.press(forDuration: 0.10, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.12)
            }
            XCTAssertTrue(fullyVisible(), "Settings row must be fully visible: \(element.identifier)")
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
        let appearance = app.buttons["map-appearance"]
        let accent = app.buttons["map-route-accent"]
        let consent = app.switches["map-provider-consent"]
        openSettings()
        reveal(appearance)
        expectValue(appearance, "Midnight")
        appearance.tap()
        app.buttons["Pulse"].tap()
        expectValue(appearance, "Pulse")
        reveal(consent)
        expectValue(consent, "1")
        reveal(accent)
        accent.tap()
        app.buttons["Violet"].tap()
        expectValue(accent, "Violet")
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
        reveal(appearance)
        expectValue(appearance, "Pulse")
        reveal(consent)
        expectValue(consent, "1")
        reveal(accent)
        expectValue(accent, "Violet")
        reveal(bold)
        expectValue(bold, "1")
        expectValue(zoom, "Wide")

        let reset = app.buttons["Reset dashboard settings"]
        reveal(reset)
        reset.tap()
        let confirmReset = app.buttons["Reset settings"]
        XCTAssertTrue(confirmReset.waitForExistence(timeout: 8), "Reset confirmation must appear before confirming.")
        confirmReset.tap()
        app.buttons["Done"].tap()
        openSettings()
        reveal(appearance)
        expectValue(appearance, "Midnight")
        reveal(consent)
        expectValue(consent, "0")
        reveal(accent)
        expectValue(accent, "Theme default")
        reveal(bold)
        expectValue(bold, "0")
        expectValue(zoom, "Standard")
    }

    @MainActor
    func testNativeCustomMapAndAppleFallbackWithLocalReplayFixture() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-isolated", "-ui-replay", "-ui-map-local-fixture"]
        app.launchEnvironment["VELOQ_TEST_ID"] = UUID().uuidString
        app.launch()
        app.buttons["Use Apple Maps instead"].tap()
        app.buttons["Open dashboard"].tap()

        func reveal(_ element: XCUIElement) {
            for _ in 0..<8 where !element.isHittable {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.77)).press(forDuration: 0.05, thenDragTo:
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.40)))
            }
            XCTAssertTrue(element.isHittable)
        }
        func openSettings() {
            app.tabBars.buttons["Home"].tap()
            let button = app.buttons["Settings"]
            XCTAssertTrue(button.waitForExistence(timeout: 8))
            button.tap()
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8))
        }
        let appearance = app.buttons["map-appearance"]
        let consent = app.switches["map-provider-consent"]
        openSettings()
        reveal(appearance)
        XCTAssertEqual(appearance.value as? String, "Apple Standard")
        appearance.tap()
        app.buttons["Mono"].tap()
        reveal(consent)
        XCTAssertEqual(consent.value as? String, "0")
        consent.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let allowed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "1"), object: consent)
        XCTAssertEqual(XCTWaiter.wait(for: [allowed], timeout: 5), .completed)
        app.buttons["Done"].tap()

        app.buttons["Start drive"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any)["gps-fix"].firstMatch.waitForExistence(timeout: 15))
        let speed = app.descendants(matching: .any)["speed-instrument"]
        let moving = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value BEGINSWITH '45 '"), object: speed)
        XCTAssertEqual(XCTWaiter.wait(for: [moving], timeout: 35), .completed)
        let custom = app.descendants(matching: .any)["custom-map-native"].firstMatch
        // The debug-only local fixture renders through native MapLibre, without
        // contacts with the third-party map service or using real GPS fixes.
        for _ in 0..<3 where !custom.isHittable { app.swipeUp() }
        XCTAssertTrue(custom.waitForExistence(timeout: 12))
        let rendered = app.descendants(matching: .any)["custom-map-ready"].firstMatch
        // Only the SDK's full-render callback exposes this element. Merely
        // creating the native view or loading JSON isn't enough to pass.
        XCTAssertTrue(rendered.waitForExistence(timeout: 15), "The local MapLibre fixture must fully render.")
        for _ in 0..<3 where !rendered.isHittable {
            // Scroll the outer cockpit through its margin; dragging the map's
            // center would pan the map instead.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.75)).press(forDuration: 0.05, thenDragTo:
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.43)))
        }
        XCTAssertTrue(rendered.isHittable)
        XCTAssertTrue(rendered.label.contains("Local renderer fixture"))
        let mapShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        mapShot.name = "custom-map-local-replay"
        mapShot.lifetime = .keepAlways
        add(mapShot)

        let end = app.buttons["End drive"]
        for _ in 0..<3 where !end.isHittable { app.swipeDown() }
        end.tap()
        app.buttons["Save and end drive"].tap()
        openSettings()
        reveal(appearance)
        appearance.tap()
        app.buttons["Apple Dark"].tap()
        XCTAssertFalse(consent.exists)
        app.buttons["Done"].tap()
        app.tabBars.buttons["History"].tap()
        let row = app.cells.firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        row.tap()
        XCTAssertTrue(app.navigationBars["Drive record"].waitForExistence(timeout: 8))
        let savedTimeline = app.sliders["Selected sample"]
        for _ in 0..<6 where !savedTimeline.isHittable {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.76)).press(forDuration: 0.05, thenDragTo:
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.40)))
        }
        XCTAssertTrue(savedTimeline.isHittable)
        XCTAssertTrue(savedTimeline.isEnabled, "The route must remain saved and scrub-able after switching to Apple Maps.")
        XCTAssertTrue(app.descendants(matching: .any)["apple-map-native"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertFalse(custom.exists, "An Apple map preference must not instantiate the custom renderer")
    }
}
