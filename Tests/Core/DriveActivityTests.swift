import Foundation
import XCTest
@testable import VeloqCore

final class DriveActivityTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let locale = Locale(identifier: "en_US_POSIX")

    private func drive() -> Drive {
        var drive = Drive(vehicleID: UUID(), vehicleName: "Private label", started: now.addingTimeInterval(-300), checkpoint: now)
        drive.seconds = 123.75
        drive.distance = 1609.344
        drive.peak = 20
        drive.title = "Private title"
        drive.notes = "Private notes"
        return drive
    }

    func testConsentDefaultsOffAndLegacyOrMalformedFieldDoesNotEnable() throws {
        XCTAssertFalse(Preferences().driveLiveActivityEnabled)
        let legacy = Data(#"{"units":"imperial","onboarded":true}"#.utf8)
        let decoded = try JSONDecoder().decode(Preferences.self, from: legacy)
        XCTAssertFalse(decoded.driveLiveActivityEnabled)
        XCTAssertEqual(decoded.units, .imperial)
        let malformed = Data(#"{"units":"imperial","driveLiveActivityEnabled":"true"}"#.utf8)
        let malformedDecoded = try JSONDecoder().decode(Preferences.self, from: malformed)
        XCTAssertFalse(malformedDecoded.driveLiveActivityEnabled)
        XCTAssertEqual(malformedDecoded.units, .imperial)
        var optedIn = decoded
        optedIn.driveLiveActivityEnabled = true
        XCTAssertTrue(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(optedIn)).driveLiveActivityEnabled)
    }

    func testOnlyOptedInRealForegroundOrdinaryRecordingMayStart() {
        var value = drive()
        func canStart(_ d: Drive, optedIn: Bool = true, real: Bool = true,
                      foreground: Bool = true, systemAllowed: Bool = true) -> Bool {
            DriveActivitySummary.canStart(drive: d, optedIn: optedIn,
                realRecorder: real, foreground: foreground, systemAllowed: systemAllowed)
        }
        XCTAssertTrue(canStart(value))
        XCTAssertFalse(canStart(value, optedIn: false))
        XCTAssertFalse(canStart(value, real: false))
        XCTAssertFalse(canStart(value, foreground: false))
        XCTAssertFalse(canStart(value, systemAllowed: false))
        value.courseSession = true
        XCTAssertFalse(canStart(value))
        value.courseSession = nil
        value.state = .paused
        XCTAssertFalse(canStart(value))
        value.state = .finished
        XCTAssertFalse(canStart(value))
    }

    func testNeutralTotalsRespectUnitsAndFreezeWhenStopped() throws {
        var value = drive()
        let metric = try XCTUnwrap(DriveActivitySummary(drive: value, units: .metric, now: now, locale: locale))
        let imperial = try XCTUnwrap(DriveActivitySummary(drive: value, units: .imperial, now: now, locale: locale))
        XCTAssertEqual(metric.phase, .recording)
        XCTAssertEqual(metric.elapsedSeconds, 123)
        XCTAssertEqual(metric.elapsedAnchor, now.addingTimeInterval(-123))
        XCTAssertEqual(metric.distanceText, "1.6 km")
        XCTAssertEqual(imperial.distanceText, "1.0 mi")
        XCTAssertEqual(metric.staleAt, now.addingTimeInterval(30))
        value.state = .paused
        let paused = try XCTUnwrap(DriveActivitySummary(drive: value, units: .metric, now: now, locale: locale))
        XCTAssertEqual(paused.phase, .paused)
        XCTAssertNil(paused.elapsedAnchor)
        XCTAssertEqual(paused.elapsedSeconds, 123)
        value.state = .finished
        XCTAssertNil(try XCTUnwrap(DriveActivitySummary(drive: value, units: .metric, now: now, locale: locale)).elapsedAnchor)
    }

    func testCorruptDataAndCourseSessionsCannotProduceDisplayState() {
        var value = drive()
        value.courseSession = true
        XCTAssertNil(DriveActivitySummary(drive: value, units: .metric, now: now))
        value.courseSession = nil
        value.seconds = .infinity
        XCTAssertNil(DriveActivitySummary(drive: value, units: .metric, now: now))
        value.seconds = -1
        XCTAssertNil(DriveActivitySummary(drive: value, units: .metric, now: now))
        value.seconds = 10
        value.distance = .nan
        XCTAssertNil(DriveActivitySummary(drive: value, units: .metric, now: now))
        value.distance = -1
        XCTAssertNil(DriveActivitySummary(drive: value, units: .metric, now: now))
    }

    func testRateLimitUsesMonotonicClockAndExplicitTransitions() {
        XCTAssertTrue(DriveActivitySummary.shouldPublish(lastUptime: nil, nowUptime: 0))
        XCTAssertFalse(DriveActivitySummary.shouldPublish(lastUptime: 20, nowUptime: 34.99))
        XCTAssertTrue(DriveActivitySummary.shouldPublish(lastUptime: 20, nowUptime: 35))
        XCTAssertTrue(DriveActivitySummary.shouldPublish(lastUptime: 20, nowUptime: 20.1, transition: true))
        XCTAssertFalse(DriveActivitySummary.shouldPublish(lastUptime: 20, nowUptime: 1))
        XCTAssertFalse(DriveActivitySummary.shouldPublish(lastUptime: 20, nowUptime: .infinity))
    }

    func testChangingSensitiveFieldsCannotAlterSummary() throws {
        let original = drive()
        var edited = original
        edited.vehicleName = "Another private vehicle"
        edited.vehicleID = UUID()
        edited.peak = 72
        edited.hardestBrake = 9
        edited.title = "Other title"; edited.notes = "Other notes"
        let a = try XCTUnwrap(DriveActivitySummary(drive: original, units: .metric, now: now, locale: locale))
        XCTAssertEqual(a, DriveActivitySummary(drive: edited, units: .metric, now: now, locale: locale))
    }
}
