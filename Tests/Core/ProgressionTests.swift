import Foundation
import XCTest
@testable import VeloqCore

final class ProgressionTests: XCTestCase {
    private let origin = Date(timeIntervalSince1970: 1_700_000_000)

    private func drive(at date: Date? = nil, distance: Double = 1_000, seconds: Double = 100,
                       moving: Double = 90, vehicle: Vehicle? = nil) -> Drive {
        let start = date ?? origin
        let end = start.addingTimeInterval(seconds + 10) // includes a paused interval
        var d = Drive(vehicleID: vehicle?.id, vehicleName: vehicle?.name ?? "", started: start, checkpoint: end)
        d.ended = end; d.state = .finished; d.distance = distance
        d.seconds = seconds; d.moving = moving; d.climb = 8
        return d
    }

    func testEmptyLogbookDoesNotInventProgress() throws {
        let car = Vehicle(make: "Example", model: "Coupe")
        let s = ProgressionSnapshot(drives: [], vehicles: [car], now: origin)
        XCTAssertEqual(s.totals.tripCount, 0)
        XCTAssertEqual(s.totals.distance, 0)
        XCTAssertEqual(s.totals.seconds, 0)
        XCTAssertNil(s.totals.meanSpeed)
        XCTAssertEqual(s.thisMonth.tripCount, 0)
        XCTAssertEqual(s.unlockedCount, 0)
        XCTAssertEqual(s.xp, 0)
        XCTAssertEqual(s.level, 1)
        XCTAssertEqual(s.levelProgress, 0)
        XCTAssertEqual(s.vehicleStats.count, 1)
        XCTAssertEqual(s.vehicleStats.first?.totals.tripCount, 0)
        XCTAssertTrue(try XCTUnwrap(s.vehicleStats.first).isInGarage)
        XCTAssertEqual(Set(s.achievements.map(\.id)).count, s.achievements.count)
        XCTAssertTrue(s.achievements.allSatisfy { $0.current == 0 && !$0.isUnlocked && $0.target > 0 })
    }

    func testRejectsUnfinishedMissingEndStationaryAndCorruptSummaries() throws {
        let real = drive()
        var active = drive(); active.state = .recording
        var paused = drive(); paused.state = .paused
        var missingEnd = drive(); missingEnd.ended = nil
        var impossibleEnd = drive(); impossibleEnd.ended = origin.addingTimeInterval(-1)
        var impossibleCheckpoint = drive(); impossibleCheckpoint.checkpoint = origin.addingTimeInterval(999)
        let stationary = drive(distance: 0, moving: 0)
        var impossibleTime = drive(); impossibleTime.seconds = 500
        var nanDistance = drive(); nanDistance.distance = .nan
        var negativeDistance = drive(); negativeDistance.distance = -10
        var infinity = drive(); infinity.moving = .infinity
        var impossibleMotion = drive(); impossibleMotion.moving = 200
        let impossibleDistance = drive(distance: 999_999)
        var impossibleAltitude = drive(); impossibleAltitude.climb = .greatestFiniteMagnitude
        let invalid = [active, paused, missingEnd, impossibleEnd, impossibleCheckpoint, stationary,
                       impossibleTime, nanDistance, negativeDistance, infinity, impossibleMotion,
                       impossibleDistance, impossibleAltitude]
        XCTAssertFalse(invalid.contains(where: ProgressionSnapshot.isRecordedTrip))
        let s = ProgressionSnapshot(drives: invalid + [real], now: origin)
        XCTAssertEqual(s.totals.tripCount, 1)
        XCTAssertEqual(s.totals.distance, 1_000)
        XCTAssertEqual(s.totals.seconds, 100)
        XCTAssertEqual(s.totals.moving, 90)
        XCTAssertEqual(s.totals.climb, 8)
        XCTAssertEqual(s.totals.recordedDays, 1)
        XCTAssertEqual(try XCTUnwrap(s.totals.meanSpeed), 1_000 / 90.0, accuracy: 0.001)
    }

    func testSavedDuplicatesEditsAndConflictsNeverInflateTotals() throws {
        let d = drive()
        var edited = d; edited.title = "After the trip"; edited.notes = "Local journal"
        let s = ProgressionSnapshot(drives: [d, edited, d], now: origin)
        XCTAssertEqual(s.totals.tripCount, 1)
        XCTAssertEqual(s.totals.distance, 1_000)
        var conflict = d; conflict.distance = 2_000
        let ambiguous = ProgressionSnapshot(drives: [d, conflict, edited], now: origin)
        XCTAssertEqual(ambiguous.totals.tripCount, 0)
        var unfinishedCopy = d; unfinishedCopy.state = .recording
        XCTAssertEqual(ProgressionSnapshot(drives: [unfinishedCopy, edited], now: origin).totals.tripCount, 1)
    }

    func testUTCMonthAndNonconsecutiveDateMilestones() throws {
        let format = ISO8601DateFormatter()
        let start = try XCTUnwrap(format.date(from: "2026-12-31T23:30:00Z"))
        let january = try XCTUnwrap(format.date(from: "2027-01-01T00:00:00Z"))
        let daysLater = try XCTUnwrap(format.date(from: "2027-01-16T12:00:00Z"))
        let drives = [drive(at: start), drive(at: january), drive(at: january.addingTimeInterval(60 * 60)), drive(at: daysLater)]
        let s = ProgressionSnapshot(drives: drives, now: daysLater.addingTimeInterval(3600))
        XCTAssertEqual(s.totals.recordedDays, 3)
        XCTAssertEqual(s.thisMonth.recordedDays, 2)
        XCTAssertEqual(s.thisMonth.distance, 3_000)
        XCTAssertEqual(s.thisMonth.tripCount, 3)
        XCTAssertTrue(try XCTUnwrap(s.achievements.first { $0.id == "three-recorded-days" }).isUnlocked)
        XCTAssertFalse(try XCTUnwrap(s.achievements.first { $0.id == "ten-recorded-days" }).isUnlocked)
        let earlier = ProgressionSnapshot(drives: drives, now: start)
        XCTAssertEqual(earlier.thisMonth.tripCount, 1)
        XCTAssertEqual(earlier.achievements, s.achievements)
    }

    func testVehicleIdentityRenamesAndArchivedDrivesRemainSeparate() throws {
        let car = Vehicle(make: "Example", model: "Coupe", nickname: "Original")
        let another = Vehicle(make: "Example", model: "Coupe", nickname: "Original")
        var renamed = car; renamed.nickname = "New name"
        let empty = Vehicle(model: "Never recorded")
        // Separate cars can have identical make/model/name. Use UUIDs, not strings.
        let drives = [drive(vehicle: car), drive(at: origin.addingTimeInterval(3_600), vehicle: car),
                      drive(distance: 600, vehicle: another), drive(distance: 200)]
        let s = ProgressionSnapshot(drives: drives, vehicles: [renamed, empty], now: origin)
        XCTAssertEqual(s.vehicleStats.count, 3)
        let active = try XCTUnwrap(s.vehicleStats.first { $0.id == car.id })
        let archived = try XCTUnwrap(s.vehicleStats.first { $0.id == another.id })
        XCTAssertEqual(active.name, "New name")
        XCTAssertEqual(active.totals.tripCount, 2)
        XCTAssertEqual(active.totals.distance, 2_000)
        XCTAssertFalse(active.isArchived)
        XCTAssertEqual(archived.name, "Original")
        XCTAssertTrue(archived.isArchived)
        XCTAssertEqual(archived.totals.distance, 600)
        XCTAssertEqual(s.unassignedTotals.distance, 200)
        XCTAssertEqual(s.vehicleStats.reduce(0) { $0 + $1.totals.tripCount } + s.unassignedTotals.tripCount, s.totals.tripCount)
        XCTAssertEqual(s.vehicleStats.reduce(0) { $0 + $1.totals.distance } + s.unassignedTotals.distance, s.totals.distance)
        XCTAssertTrue(try XCTUnwrap(s.achievements.first { $0.id == "two-vehicles" }).isUnlocked)
    }

    func testStableRetrospectiveMilestonesDoNotUseSpeedBrakingOrCourseFlags() throws {
        let car = Vehicle(model: "Test")
        var a = drive(distance: 10_000, seconds: 1_000, moving: 950, vehicle: car)
        a.peak = 12; a.hardestBrake = 1
        var b = a; b.peak = 84; b.hardestBrake = 11; b.courseSession = true
        let s = ProgressionSnapshot(drives: [a], vehicles: [car], now: origin)
        let t = ProgressionSnapshot(drives: [b], vehicles: [car], now: origin)
        XCTAssertEqual(s.achievements, t.achievements)
        XCTAssertEqual(s.unlockedCount, 3)
        XCTAssertEqual(s.level, 2)
        XCTAssertEqual(s.xp, 300)
        XCTAssertEqual(s.xpToLevel, 300)
        XCTAssertTrue(try XCTUnwrap(s.achievements.first { $0.id == "ten-km" }).isUnlocked)
        XCTAssertEqual(try XCTUnwrap(s.achievements.first { $0.id == "hundred-km" }).fraction, 0.1, accuracy: 0.001)
        XCTAssertEqual(s.totals.distance, t.totals.distance)
        XCTAssertEqual(s.totals.seconds, t.totals.seconds)
    }

    func testCappedCompletionAndReorderingAreDeterministic() throws {
        let car = Vehicle(model: "One"), other = Vehicle(model: "Two")
        let drives = (0..<10).map { day in
            drive(at: origin.addingTimeInterval(Double(day * 86_400)), distance: 50_000,
                  seconds: 4_000, moving: 3_500, vehicle: day % 2 == 0 ? car : other)
        }
        let s = ProgressionSnapshot(drives: drives, vehicles: [car, other], now: origin)
        let reversed = ProgressionSnapshot(drives: Array(drives.reversed()), vehicles: [other, car], now: origin)
        XCTAssertEqual(s.totals, reversed.totals)
        XCTAssertEqual(s.vehicleStats, reversed.vehicleStats)
        XCTAssertEqual(s.achievements, reversed.achievements)
        XCTAssertEqual(s.unlockedCount, s.achievements.count)
        XCTAssertEqual(s.levelProgress, 1)
        XCTAssertEqual(s.xpToLevel, 0)
        XCTAssertTrue(s.achievements.allSatisfy { $0.current == $0.target && $0.isUnlocked })
    }

    func testLiveLogbookFinishReopenAndDeleteReconcilesActualMeasuredProgress() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("log.sqlite")
        let car = Vehicle(make: "Example", model: "Coupe")
        var d = Drive(vehicleID: car.id, vehicleName: car.name, started: origin, checkpoint: origin)
        do {
            let store = try Logbook(url: url)
            try store.save(car); try store.save(d)
            var engine = TelemetryEngine()
            for second in 0...7 {
                let time = origin.addingTimeInterval(Double(second))
                let p = try XCTUnwrap(engine.ingest(Fix(time: time, latitude: 0,
                    longitude: Double(second * 20) / 111_194.9266, horizontalAccuracy: 3,
                    speed: 20, speedAccuracy: 0.4), now: time))
                d.append(p); try store.save(d, point: p)
            }
            XCTAssertEqual(ProgressionSnapshot(drives: try store.drives(active: true), now: origin).totals.tripCount, 0)
            XCTAssertEqual(ProgressionSnapshot(drives: try store.drives(active: false), now: origin).totals.tripCount, 0)
            d.tick(origin.addingTimeInterval(8)); d.ended = d.checkpoint; d.state = .finished
            try store.save(d)
        }
        let reopened = try Logbook(url: url)
        func snapshot() throws -> ProgressionSnapshot {
            ProgressionSnapshot(drives: try reopened.drives(active: false), vehicles: try reopened.vehicles(), now: origin)
        }
        let s = try snapshot()
        XCTAssertEqual(s.totals.tripCount, 1)
        XCTAssertEqual(s.totals.distance, 140, accuracy: 0.01)
        XCTAssertEqual(s.totals.seconds, 8)
        XCTAssertTrue(try XCTUnwrap(s.achievements.first { $0.id == "first-outing" }).isUnlocked)
        try reopened.deleteVehicle(car.id)
        XCTAssertTrue(try XCTUnwrap(try snapshot().vehicleStats.first).isArchived)
        try reopened.deleteDrive(d.id)
        let empty = try snapshot()
        XCTAssertEqual(empty.totals.tripCount, 0)
        XCTAssertEqual(empty.totals.distance, 0)
        XCTAssertEqual(empty.unlockedCount, 0)
        XCTAssertEqual(empty.xp, 0)
        XCTAssertTrue(try reopened.points(for: d.id).isEmpty)
    }
}
