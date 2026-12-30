import Foundation
import XCTest
@testable import VeloqCore

final class DriveAssistTests: XCTestCase {
    private let origin = Date(timeIntervalSince1970: 1_700_000_000)
    private func session() -> Drive {
        var d = Drive(started: origin, checkpoint: origin)
        d.state = .finished; d.courseSession = true
        return d
    }
    /// Parked for three seconds before launch, then 4 m/s² in a straight line.
    /// 60 mph occurs at 6.706 s and 402.336 m at 14.184 s after launch.
    private func trace() -> [TrackPoint] {
        (-3...16).map { second in
            let t = Double(max(second, 0)), speed = 4 * t, distance = 2 * t * t
            return TrackPoint(time: origin.addingTimeInterval(Double(second)), latitude: 0,
                              longitude: distance / 111_194.9266, accuracy: 1.5, segment: 0,
                              speed: speed, source: .receiver, distance: 0, movingSeconds: 0,
                              receiverSpeed: speed, receiverSpeedAccuracy: 0.25)
        }
    }
    func testOneShotGateNeverStartsOnArmingOrOnAFlicker() {
        var gate = AutoDriveGate(at: 100)
        XCTAssertEqual(gate.decision(at: 101, active: true), .wait)
        gate.update(vehicleMoving: true, at: 105)
        gate.update(vehicleMoving: false, at: 116)
        XCTAssertEqual(gate.decision(at: 125, active: true), .wait)
        gate.update(vehicleMoving: true, at: 126)
        gate.update(vehicleMoving: true, at: 130)
        XCTAssertEqual(gate.decision(at: 137.99, active: true), .wait)
        XCTAssertEqual(gate.decision(at: 138, active: true), .start)
        XCTAssertEqual(gate.decision(at: 138, active: false), .expire)
        XCTAssertEqual(gate.decision(at: 1_000, active: true), .expire)
    }
    func testStraightFixtureBracketsAnalyticCrossings() throws {
        let runs = CourseAnalysis.runs(drive: session(), points: trace())
        XCTAssertEqual(runs.count, 1)
        let run = try XCTUnwrap(runs.first)
        let sixty = try XCTUnwrap(run.sixty), quarter = try XCTUnwrap(run.quarter)
        XCTAssertLessThanOrEqual(sixty.earliest, 6.7056)
        XCTAssertGreaterThanOrEqual(sixty.latest, 6.7056)
        XCTAssertLessThanOrEqual(quarter.earliest, sqrt(402.336 / 2))
        XCTAssertGreaterThanOrEqual(quarter.latest, sqrt(402.336 / 2))
        XCTAssertLessThanOrEqual(quarter.latest - quarter.earliest, 4.5)
    }
    func testPublicAndLiveSessionsCannotProduceEstimates() {
        var d = session()
        d.courseSession = nil
        XCTAssertTrue(CourseAnalysis.runs(drive: d, points: trace()).isEmpty)
        d.courseSession = true
        for state in [DriveState.recording, .paused] {
            d.state = state
            XCTAssertTrue(CourseAnalysis.runs(drive: d, points: trace()).isEmpty)
        }
    }
    func testNoTimingAcrossDropoutsOrUnknownVelocityOrColdStarts() {
        let points = trace()
        var changed = points
        // All points from here onward are in the resumed recording segment.
        for i in 6..<changed.count { changed[i].segment = 1 }
        XCTAssertTrue(CourseAnalysis.runs(drive: session(), points: changed).isEmpty)
        changed = points; changed.remove(at: 7)
        XCTAssertTrue(CourseAnalysis.runs(drive: session(), points: changed).isEmpty)
        changed = points; changed[7].source = .position
        XCTAssertTrue(CourseAnalysis.runs(drive: session(), points: changed).isEmpty)
        changed = points; changed[7].accuracy = 9
        XCTAssertTrue(CourseAnalysis.runs(drive: session(), points: changed).isEmpty)
        changed = points; changed[7].receiverSpeedAccuracy = nil
        XCTAssertTrue(CourseAnalysis.runs(drive: session(), points: changed).isEmpty)
        XCTAssertTrue(CourseAnalysis.runs(drive: session(), points: Array(points.dropFirst(4))).isEmpty)
    }
    func testDirectionChangeRejectsQuarterMileAndPreservesConfirmedSpeed() throws {
        var points = trace()
        let turn = 11 // t = 8, 128 metres east
        let bearing = points[turn].longitude
        for i in (turn + 1)..<points.count {
            points[i].latitude = points[i].longitude - bearing
            points[i].longitude = bearing
        }
        let r = try XCTUnwrap(CourseAnalysis.runs(drive: session(), points: points).first)
        XCTAssertNotNil(r.sixty)
        XCTAssertNil(r.quarter)
    }
    func testReceiverUncertaintyIsStoredWithoutInventingOldPrecision() throws {
        var engine = TelemetryEngine()
        let sample = Fix(time: origin, latitude: 20, longitude: 50, horizontalAccuracy: 2,
                         speed: 0.2, speedAccuracy: 0.4)
        let point = try XCTUnwrap(engine.ingest(sample, now: origin))
        XCTAssertEqual(point.speed, 0)
        XCTAssertEqual(point.receiverSpeed, 0.2)
        XCTAssertEqual(point.receiverSpeedAccuracy, 0.4)
        let raw = try JSONEncoder().encode(point)
        var obj = try XCTUnwrap(JSONSerialization.jsonObject(with: raw) as? [String: Any])
        obj["receiverSpeed"] = nil; obj["receiverSpeedAccuracy"] = nil
        let old = try JSONDecoder().decode(TrackPoint.self, from: JSONSerialization.data(withJSONObject: obj))
        XCTAssertNil(old.receiverSpeed)
        XCTAssertNil(old.receiverSpeedAccuracy)
        let driveData = try JSONEncoder().encode(session())
        var driveObj = try XCTUnwrap(JSONSerialization.jsonObject(with: driveData) as? [String: Any])
        driveObj["courseSession"] = nil
        let oldDrive = try JSONDecoder().decode(Drive.self, from: JSONSerialization.data(withJSONObject: driveObj))
        XCTAssertNil(oldDrive.courseSession)
        XCTAssertTrue(CourseAnalysis.runs(drive: oldDrive, points: trace()).isEmpty)
    }
    func testAmbiguousCrossingIsNotRetimedAtALaterAcceleration() throws {
        var points = trace()
        // May have crossed at t=6, then fell below 60 mph before a later clear crossing.
        // A later clean pair must not hide the earlier uncertainty.
        for i in 9...14 {
            points[i].receiverSpeed = i == 9 ? 26.8 : 25.9
            points[i].receiverSpeedAccuracy = 0.4
        }
        let r = try XCTUnwrap(CourseAnalysis.runs(drive: session(), points: points).first)
        XCTAssertNil(r.sixty)
        XCTAssertNotNil(r.quarter)
    }
}
