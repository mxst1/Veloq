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

    func testStationaryTraceStaysPinnedAndRejectsPlausibleCoordinateJump() throws {
        var e = TelemetryEngine()
        let parked = try XCTUnwrap(put(&e, fix(0, 0, speed: 0)))
        for second in 1...8 {
            let still = try XCTUnwrap(put(&e, fix(Double(second), Double(second % 4), speed: 0)))
            XCTAssertEqual(still.longitude, parked.longitude)
            XCTAssertEqual(still.distance, 0)
        }
        XCTAssertNil(put(&e, fix(9, 55, speed: 0)))
        XCTAssertEqual(put(&e, fix(10, 0, speed: 0))?.distance, 0)
    }

    func testPausesAndGPSGapsStayOutOfAscentAndExports() throws {
        var e = TelemetryEngine()
        var f = fix(0, 0)
        f.altitude = 10; f.verticalAccuracy = 2
        let a = try XCTUnwrap(put(&e, f))
        f = fix(1, 10); f.altitude = 17; f.verticalAccuracy = 2
        let b = try XCTUnwrap(put(&e, f))
        let c = try XCTUnwrap(put(&e, fix(20, 900, speed: -1)))
        var d = Drive(started: start, checkpoint: start)
        [a,b,c].forEach { d.append($0) }
        XCTAssertEqual(d.climb, 7)
        d.state = .paused
        d.tick(start.addingTimeInterval(100))
        XCTAssertEqual(d.seconds, 20)
        let xml = RouteExport.gpx([a,b,c])
        XCTAssertEqual(xml.components(separatedBy: "<trkseg>").count - 1, 2)
        let rows = RouteExport.csv([a,c]).split(separator: "\n")
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows.last?.split(separator: ",", omittingEmptySubsequences: false)[5], "")
    }

    func testRealisticSpeedStepSettlesQuicklyAndPeakUsesUnsmoothedReading() throws {
        var e = TelemetryEngine()
        var d = Drive(started: start, checkpoint: start)
        for (i, speed) in [10.0, 12, 14, 16, 16].enumerated() {
            d.append(try XCTUnwrap(put(&e, fix(Double(i), Double(i) * 13, speed: speed))))
        }
        XCTAssertEqual(d.peak, 16)
        XCTAssertEqual(try XCTUnwrap(e.displaySpeed), 16, accuracy: 0.2)
    }
    func testContinuousTwoHourTrace() throws {
        var e = TelemetryEngine()
        var d = Drive(started: start, checkpoint: start)
        for second in 0...7200 {
            let p = try XCTUnwrap(put(&e, fix(Double(second), Double(second) * 20, speed: 20)))
            d.append(p)
        }
        XCTAssertEqual(d.distance, 144_000, accuracy: 0.1)
        XCTAssertEqual(d.seconds, 7200)
        XCTAssertEqual(d.moving, 7200)
        XCTAssertEqual(d.segment, 0)
    }

    func testFreshPositionsWithUnknownReceiverSpeedAccuracy() throws {
        // Core Location can report a numerical receiver velocity while its
        // uncertainty remains -1 (including the native Simulator route).
        // Don't trust that velocity or invent uncertainty: use displacement.
        var e = TelemetryEngine()
        var d = Drive(started: start, checkpoint: start)
        for second in 0...5 {
            var sample = fix(Double(second), Double(second) * 20, speed: 20)
            sample.horizontalAccuracy = 5
            sample.speedAccuracy = -1
            let p = try XCTUnwrap(put(&e, sample))
            XCTAssertNil(p.receiverSpeed)
            XCTAssertNil(p.receiverSpeedAccuracy)
            if second > 0 {
                XCTAssertEqual(p.source, .position)
                XCTAssertEqual(try XCTUnwrap(p.speed), 20, accuracy: 0.02)
            } else {
                XCTAssertNil(p.speed)
            }
            d.append(p)
        }
        XCTAssertEqual(d.distance, 100, accuracy: 0.02)
        XCTAssertEqual(try XCTUnwrap(e.displaySpeed), 20, accuracy: 0.02)
    }
}

