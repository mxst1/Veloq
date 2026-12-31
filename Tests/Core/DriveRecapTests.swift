import XCTest
@testable import VeloqCore

final class DriveRecapTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)
    private func drive() -> Drive {
        var drive = Drive(started: start, checkpoint: start)
        drive.state = .finished; drive.ended = start.addingTimeInterval(500)
        drive.vehicleName = "Private vehicle name"
        drive.title = "Private title"; drive.notes = "Private notes"
        drive.distance = 2_300; drive.seconds = 500; drive.moving = 300
        drive.peak = 16; drive.climb = 20
        return drive
    }
    private func point(_ index: Int, _ lat: Double, _ lon: Double, segment: Int = 0,
                       altitude: Double? = 300) -> TrackPoint {
        TrackPoint(time: start.addingTimeInterval(Double(index)), latitude: lat, longitude: lon,
                   accuracy: 4, segment: segment, speed: 12, source: .receiver, altitude: altitude,
                   course: 90, acceleration: nil, lateralG: nil, distance: 12, movingSeconds: 1)
    }

    func testShareDefaultsToOnlyMeasuredStatistics() {
        let points = [point(0, 43, -88), point(1, 43.001, -88.002)]
        let data = DriveSharePayload(drive: drive(), points: points, options: .init())
        XCTAssertEqual(data.distance, 2_300)
        XCTAssertEqual(data.seconds, 500)
        XCTAssertEqual(data.ascent, 20)
        XCTAssertNil(data.day)
        XCTAssertNil(data.vehicle)
        XCTAssertTrue(data.route.isEmpty)
        XCTAssertEqual(Set(Mirror(reflecting: data).children.compactMap { $0.label }),
                       Set(["distance", "seconds", "ascent", "day", "vehicle", "route"]))
    }

    func testEachDisclosureRequiresSeparateOptInAndDateIsDayOnly() {
        let points = [point(0, 43, -88), point(1, 43.001, -88.002)]
        let date = DriveSharePayload(drive: drive(), points: points, options: .init(date: true))
        XCTAssertEqual(date.day, Calendar.current.startOfDay(for: start))
        XCTAssertNil(date.vehicle)
        XCTAssertTrue(date.route.isEmpty)
        let car = DriveSharePayload(drive: drive(), points: points, options: .init(vehicle: true))
        XCTAssertEqual(car.vehicle, "Private vehicle name")
        XCTAssertNil(car.day)
        XCTAssertTrue(car.route.isEmpty)
        let route = DriveSharePayload(drive: drive(), points: points, options: .init(route: true))
        XCTAssertNil(route.day)
        XCTAssertNil(route.vehicle)
        XCTAssertEqual(route.route.count, 1)
        XCTAssertEqual(route.route[0].count, 2)
    }

    func testOutlineIsNormalizedAndDoesNotJoinDatelineOrPausedSegments() {
        let points = [point(0, 10, 179.99), point(1, 10, -179.99),
                      point(2, 10.015, -179.99, segment: 1), point(3, 10.02, -179.98, segment: 1)]
        let shape = DriveSharePayload.routeShape(points)
        XCTAssertEqual(shape.count, 2)
        XCTAssertTrue(shape.allSatisfy { $0.count == 2 })
        XCTAssertTrue(shape.flatMap { $0 }.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) })
        // The actual first edge covers a large part of this local outline,
        // not a 360-degree teleport that dwarfs the other segment.
        XCTAssertGreaterThan(abs(shape[0][1].x - shape[0][0].x), 0.5)
        XCTAssertGreaterThan(abs(shape[1][1].x - shape[1][0].x), 0.25)
    }

    func testMissingAndInvalidDataCannotBecomeMadeUpRouteOrElevation() {
        var invalid = drive()
        invalid.seconds = .infinity; invalid.distance = -.infinity; invalid.climb = .nan
        let one = point(0, 43, -88, altitude: nil)
        let data = DriveSharePayload(drive: invalid, points: [one], options: .init(route: true))
        XCTAssertNil(data.seconds); XCTAssertNil(data.distance); XCTAssertNil(data.ascent)
        XCTAssertTrue(data.route.isEmpty)
        XCTAssertTrue(DriveSharePayload.routeShape([one, point(1, 43, -88)]).isEmpty)
        XCTAssertTrue(DriveSharePayload.routeShape([one, point(1, .nan, -88), point(2, 43.1, -88)]).isEmpty)
    }
}
