import Foundation
import XCTest
@testable import VeloqCore

final class MapPreferenceTests: XCTestCase {
    func testDefaultMidnightRequiresMapConsent() {
        var prefs = Preferences()
        XCTAssertEqual(prefs.map, .midnight)
        XCTAssertNil(prefs.routeAccent)
        XCTAssertFalse(prefs.usesExternalMapTiles)
        prefs.externalMapTilesAllowed = true
        XCTAssertFalse(prefs.usesExternalMapTiles, "No third-party map before onboarding completes")
        prefs.onboarded = true
        XCTAssertTrue(prefs.usesExternalMapTiles)
        prefs.selectMap(.pulse)
        XCTAssertTrue(prefs.usesExternalMapTiles, "Style changes on the same provider don't need a repeat opt-in")
        prefs.selectMap(.satellite)
        XCTAssertFalse(prefs.usesExternalMapTiles)
        XCTAssertEqual(prefs.externalMapTilesAllowed, false)
        prefs.selectMap(.mono)
        XCTAssertFalse(prefs.usesExternalMapTiles, "Going back to Veloq maps does not reverse an opt-out")
    }

    func testExactCustomMapSetAndColorPalette() {
        XCTAssertEqual(MapLook.allCases.filter(\.isCustom), [.midnight, .mono, .pulse])
        XCTAssertEqual(MapLook.allCases.filter { !$0.isCustom }, [.standard, .dark, .satellite, .perspective, .simple])
        XCTAssertEqual(MapLook.standard.rawValue, "Standard")
        XCTAssertEqual(MapLook.standard.label, "Apple Standard")
        XCTAssertEqual(Set(MapRouteAccent.allCases.map(\.hex)).count, MapRouteAccent.allCases.count)
        XCTAssertTrue(MapRouteAccent.allCases.allSatisfy { $0.hex <= 0xFFFFFF })
    }

    func testMigrateLegacyAppleChoiceWithoutOverwritingOtherPreferences() throws {
        let vehicle = UUID()
        let data = Data("""
        {"onboarded":true,"units":"imperial","theme":"Pure","tint":"Mint","dial":"Digital",
         "widgets":["Elevation","Elapsed"],"map":"Satellite","mapDistance":"wide","boldRoute":true,
         "headingUp":true,"haptics":false,"animations":false,"activeVehicle":"\(vehicle.uuidString)"}
        """.utf8)
        let prefs = try JSONDecoder().decode(Preferences.self, from: data)
        XCTAssertTrue(prefs.onboarded)
        XCTAssertEqual(prefs.units, .imperial)
        XCTAssertEqual(prefs.theme, .pure)
        XCTAssertEqual(prefs.tint, .mint)
        XCTAssertEqual(prefs.dial, .digital)
        XCTAssertEqual(prefs.widgets, [.altitude, .elapsed])
        XCTAssertEqual(prefs.map, .satellite)
        XCTAssertEqual(prefs.mapDistance, .wide)
        XCTAssertEqual(prefs.boldRoute, true)
        XCTAssertNil(prefs.routeAccent)
        XCTAssertFalse(prefs.usesExternalMapTiles)
        XCTAssertTrue(prefs.headingUp)
        XCTAssertFalse(prefs.haptics)
        XCTAssertFalse(prefs.animations)
        XCTAssertEqual(prefs.activeVehicle, vehicle)
    }

    func testUnrecognizedOrMissingLegacyMapDoesNotOptInOrEraseTheme() throws {
        for old in ["", ",\"map\":\"Unrecognized\"", ",\"map\":null"] {
            let data = Data("{\"onboarded\":true,\"theme\":\"Pure\",\"externalMapTilesAllowed\":true\(old)}".utf8)
            let prefs = try JSONDecoder().decode(Preferences.self, from: data)
            XCTAssertEqual(prefs.map, .midnight)
            XCTAssertTrue(prefs.onboarded)
            XCTAssertEqual(prefs.theme, .pure)
            XCTAssertFalse(prefs.usesExternalMapTiles)
        }
    }

    func testCustomAppearanceAndOptionalAccentRoundTrip() throws {
        var prefs = Preferences()
        prefs.onboarded = true
        prefs.selectMap(.pulse)
        prefs.externalMapTilesAllowed = true
        prefs.routeAccent = .violet
        prefs.mapDistance = .close
        prefs.boldRoute = true
        let decoder = JSONDecoder(), encoder = JSONEncoder()
        let restored = try decoder.decode(Preferences.self, from: encoder.encode(prefs))
        XCTAssertEqual(restored.map, .pulse)
        XCTAssertEqual(restored.routeAccent, .violet)
        XCTAssertEqual(restored.mapDistance, .close)
        XCTAssertEqual(restored.boldRoute, true)
        XCTAssertTrue(restored.usesExternalMapTiles)
        prefs.routeAccent = nil
        prefs.externalMapTilesAllowed = false
        let revoked = try decoder.decode(Preferences.self, from: encoder.encode(prefs))
        XCTAssertNil(revoked.routeAccent)
        XCTAssertEqual(revoked.externalMapTilesAllowed, false)
        XCTAssertFalse(revoked.usesExternalMapTiles)
    }
}
