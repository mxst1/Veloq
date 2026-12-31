import XCTest
import Foundation
@testable import VeloqCore

final class AutomaticDriveTests: XCTestCase {
    private let origin = Date(timeIntervalSince1970: 1_700_000_000)

    func testPersistentGateDoesNotTimeOutButRequiresRealDepartureAfterReview() {
        var g = AutoDriveGate(at: 100, persistent: true, requiresDeparture: true)
        g.update(vehicleMoving: true, at: 1_500)
        XCTAssertEqual(g.decision(at: 1_512, active: true), .wait)
        g.update(vehicleMoving: false, at: 1_513)  // ambiguity alone does not unblock
        g.update(vehicleMoving: true, at: 1_514)
        XCTAssertEqual(g.decision(at: 1_526, active: true), .wait)
        g.update(vehicleMoving: false, confirmedNonVehicle: true, at: 1_527)
        g.update(vehicleMoving: true, at: 1_530)
        XCTAssertEqual(g.decision(at: 1_541.99, active: true), .wait)
        XCTAssertEqual(g.decision(at: 1_542, active: true), .start)
    }
    func testInterruptionClearsMotionAndInactiveNeverStarts() {
        var g = AutoDriveGate(at: 1, persistent: true)
        g.update(vehicleMoving: true, at: 2)
        XCTAssertEqual(g.decision(at: 14, active: false), .expire)
        g.resetWindow()
        XCTAssertEqual(g.decision(at: 999, active: true), .wait)
        g.update(vehicleMoving: true, at: 1_000)
        XCTAssertEqual(g.decision(at: 1_012, active: true), .start)
    }
    private func point(_ offset: Int, speed: Double = 0, source: SpeedSource? = .receiver, uncertainty: Double? = 0.2) -> TrackPoint {
        TrackPoint(time: origin.addingTimeInterval(Double(offset)), latitude: 0, longitude: 0,
                   accuracy: 5, segment: 0, speed: speed, source: source, distance: 0,
                   movingSeconds: 0, receiverSpeed: speed, receiverSpeedAccuracy: uncertainty)
    }
    func testLongAccurateStopOnlyPausesAfterFiveMinutes() {
        var g = AutoDriveStopGate()
        for second in 0..<300 {
            let p = point(second)
            XCTAssertFalse(g.observe(p, now: p.time))
        }
        let final = point(300)
        XCTAssertTrue(g.observe(final, now: final.time))
    }
    func testTrafficDropoutAndUncertainSpeedCannotFinishDetectedTrip() {
        var g = AutoDriveStopGate()
        for second in 0...120 {
            let p = point(second)
            XCTAssertFalse(g.observe(p, now: p.time))
        }
        let moving = point(121, speed: 10)
        XCTAssertFalse(g.observe(moving, now: moving.time))
        for second in 122...300 {
            let p = point(second)
            XCTAssertFalse(g.observe(p, now: p.time))
        }
        let gap = point(450)
        XCTAssertFalse(g.observe(gap, now: gap.time))
        let weak = point(451, uncertainty: 2.5)
        XCTAssertFalse(g.observe(weak, now: weak.time))
        let estimate = point(452, source: .position)
        XCTAssertFalse(g.observe(estimate, now: estimate.time))
        let stale = point(453)
        XCTAssertFalse(g.observe(stale, now: stale.time.addingTimeInterval(15)))
        let newStationary = point(700)
        XCTAssertFalse(g.observe(newStationary, now: newStationary.time))
    }
    func testReceiverWatchdogBoundsUnconfirmedDraftWithoutClaimingAStop() {
        XCTAssertFalse(AutoDriveStopGate.needsReviewWithoutSignal(now: origin.addingTimeInterval(179), acceptedSince: origin, latest: nil))
        XCTAssertTrue(AutoDriveStopGate.needsReviewWithoutSignal(now: origin.addingTimeInterval(180), acceptedSince: origin, latest: nil))
        XCTAssertFalse(AutoDriveStopGate.needsReviewWithoutSignal(now: origin.addingTimeInterval(180), acceptedSince: origin, latest: origin.addingTimeInterval(179)))
        XCTAssertTrue(AutoDriveStopGate.needsReviewWithoutSignal(now: origin.addingTimeInterval(28801), acceptedSince: origin, latest: origin.addingTimeInterval(28800)))
    }
    func testConsentMigrationDefaultsOffAndBatterySaverDefaultsOn() throws {
        let defaults = try JSONDecoder().decode(Preferences.self, from: Data(#"{"driveLiveActivityEnabled":true}"#.utf8))
        XCTAssertFalse(defaults.autoDriveEnabled)
        XCTAssertTrue(defaults.energySavingEnabled)
        XCTAssertTrue(defaults.driveLiveActivityEnabled)
        let malformed = try JSONDecoder().decode(Preferences.self, from: Data(#"{"autoDriveEnabled":"yes","energySavingEnabled":null}"#.utf8))
        XCTAssertFalse(malformed.autoDriveEnabled)
        XCTAssertTrue(malformed.energySavingEnabled)
        var choice = defaults
        choice.autoDriveEnabled = true; choice.energySavingEnabled = false
        let roundTrip = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(choice))
        XCTAssertTrue(roundTrip.autoDriveEnabled)
        XCTAssertFalse(roundTrip.energySavingEnabled)
    }
    func testBatteryPolicyDoesNotDownsampleCourseSessions() {
        XCTAssertEqual(DriveSensorPolicy(saverEnabled: true, background: false, lowPower: false, course: false).motionInterval, 0.2)
        let background = DriveSensorPolicy(saverEnabled: true, background: true, lowPower: false, course: false)
        XCTAssertEqual(background.motionInterval, 0.5)
        XCTAssertEqual(background.checkpointInterval, 15)
        XCTAssertEqual(background, DriveSensorPolicy(saverEnabled: true, background: false, lowPower: true, course: false))
        XCTAssertEqual(DriveSensorPolicy(saverEnabled: false, background: true, lowPower: true, course: false).checkpointInterval, 5)
        XCTAssertEqual(DriveSensorPolicy(saverEnabled: true, background: true, lowPower: true, course: true).motionInterval, 0.2)
    }
    func testDraftIsOutsideFinishedLogUntilReviewedAndDiscardCascades() throws {
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: parent) }
        let book = try Logbook(url: parent.appendingPathComponent("test.sqlite"))
        var d = Drive(started: origin, checkpoint: origin, state: .paused, automaticCandidate: true)
        try book.save(d, point: point(0))
        XCTAssertTrue(try book.drives(active: false).isEmpty)
        XCTAssertEqual(try book.drives(active: true).first?.automaticCandidate, true)
        XCTAssertEqual(try book.points(for: d.id).count, 1)
        try book.deleteDrive(d.id)
        XCTAssertTrue(try book.drives(active: true).isEmpty)
        XCTAssertTrue(try book.points(for: d.id).isEmpty)
        d.id = UUID()
        try book.save(d)
        d.automaticCandidate = nil
        d.state = .finished
        d.ended = origin.addingTimeInterval(500)
        try book.save(d)
        XCTAssertTrue(try book.drives(active: true).isEmpty)
        XCTAssertEqual(try book.drives(active: false).first?.automaticCandidate, nil)
    }
}
