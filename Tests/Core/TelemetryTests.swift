import XCTest
@testable import VeloqCore

final class TelemetryTests: XCTestCase {
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    func fix(_ t: Double, _ meters: Double, speed: Double = 10) -> Fix {
        Fix(time: start.addingTimeInterval(t), latitude: 0, longitude: meters / 111_194.9266,
            horizontalAccuracy: 3, speed: speed, speedAccuracy: 0.4, course: 90, courseAccuracy: 2)
    }
    func put(_ e: inout TelemetryEngine, _ f: Fix) -> TrackPoint? { e.ingest(f, now: f.time) }

    func testIrregularTenMeterPerSecondRoute() throws {
        var engine = TelemetryEngine()
        var drive = Drive(started: start, checkpoint: start)
        for t in [0.0, 1, 2.5, 4, 5.2, 7, 9] {
            drive.append(try XCTUnwrap(put(&engine, fix(t, t * 10))))
        }
        XCTAssertEqual(drive.distance, 90, accuracy: 0.01)
        XCTAssertEqual(drive.moving, 9)
        XCTAssertEqual(try XCTUnwrap(drive.meanSpeed), 10, accuracy: 0.01)
        XCTAssertEqual(engine.displaySpeed, 10)
    }

    func testParkedReceiverAndUnknownSpeedNeverInventDistance() throws {
        for v in [0.0, -1.0] {
            var e = TelemetryEngine()
            for i in 0..<90 {
                let point = try XCTUnwrap(put(&e, fix(Double(i), Double(i % 3), speed: v)))
                XCTAssertEqual(point.distance, 0)
                XCTAssertEqual(point.speed, v == 0 ? 0 : nil)
            }
        }
    }
    func testInvalidOutOfOrderAndStaleSamplesDoNotMoveAnchor() {
        var e = TelemetryEngine()
        _ = put(&e, fix(0, 0))
        XCTAssertNil(put(&e, fix(0, 100)))
        XCTAssertNil(put(&e, fix(1, 1200)))
        XCTAssertNil(e.ingest(fix(1, 10), now: start.addingTimeInterval(30)))
        var bad = fix(1, 10)
        bad.latitude = .nan
        XCTAssertNil(put(&e, bad))
        bad = fix(1, 10)
        bad.horizontalAccuracy = 100
        XCTAssertNil(put(&e, bad))
        XCTAssertEqual(put(&e, fix(2, 20))!.distance, 20, accuracy: 0.01)
    }
    func testLossStartsSeparateSegmentAndUncertainSpeedUsesPosition() throws {
        var e = TelemetryEngine()
        _ = put(&e, fix(0, 0))
        var uncertain = fix(2, 20, speed: 45)
        uncertain.speedAccuracy = 12
        let point = try XCTUnwrap(put(&e, uncertain))
        XCTAssertEqual(point.source, .position)
        XCTAssertEqual(point.speed!, 10, accuracy: 0.01)
        let recovered = try XCTUnwrap(put(&e, fix(20, 900, speed: -1)))
        XCTAssertNil(recovered.speed)
        XCTAssertNil(recovered.acceleration)
        XCTAssertEqual(recovered.distance, 0)
        XCTAssertEqual(recovered.segment, 1)
        XCTAssertNil(e.displaySpeed)
    }
    func testMotionDisagreementSuppressesGEstimates() {
        var e = TelemetryEngine()
        _ = put(&e, fix(0, 0))
        let f = fix(1, 10)
        let p = e.ingest(f, now: f.time, motion: MotionCheck(time: f.time, accelerationG: 0.9, rotationRate: 2))
        XCTAssertNil(p?.lateralG)
        XCTAssertNil(p?.acceleration)
    }
    func testProgressCountsQualifiedDaysOnly() {
        var d = Drive(started: start, checkpoint: start)
        d.distance = 400
        var empty = Drive(started: start.addingTimeInterval(86400), checkpoint: start)
        empty.distance = 2
        XCTAssertEqual(DriverStats(drives: [d,d,d,empty]).xp, 25)
        XCTAssertEqual(UnitSystem.imperial.length(1609.344), 1)
    }
}

