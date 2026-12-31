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

    private func recapDate(_ iso: String) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: iso))
    }

    private func recapCalendar(_ zone: String = "America/Chicago", firstDay: Int = 2) throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: zone))
        calendar.firstWeekday = firstDay
        calendar.minimumDaysInFirstWeek = 1
        return calendar
    }

    func testRecapUsesLocalStartDateAcrossMidnightAndYear() throws {
        let calendar = try recapCalendar()
        // These are both January 1 in UTC, but the first trip started in
        // December locally and finished in January. It belongs only to December.
        let oldStart = try recapDate("2027-01-01T05:59:00Z")
        let newStart = try recapDate("2027-01-01T06:00:00Z")
        let now = try recapDate("2027-01-02T06:00:00Z")
        let old = drive(at: oldStart, distance: 1_200)
        let new = drive(at: newStart, distance: 2_400)
        let previousFirst = drive(at: try recapDate("2026-12-01T06:00:00Z"), distance: 600)
        let recap = try XCTUnwrap(PeriodDriveRecap(drives: [old, new, previousFirst], period: .month,
                                                     now: now, calendar: calendar))
        XCTAssertEqual(recap.interval.start, newStart)
        XCTAssertEqual(recap.interval.end, try recapDate("2027-02-01T06:00:00Z"))
        XCTAssertEqual(recap.comparisonInterval.start, try recapDate("2026-12-01T06:00:00Z"))
        XCTAssertEqual(recap.comparisonInterval.end, try recapDate("2026-12-02T06:00:00Z"))
        XCTAssertEqual(recap.current.distance, 2_400)
        XCTAssertEqual(recap.previous.distance, 600)
        XCTAssertEqual(recap.current.tripCount, 1)
        XCTAssertEqual(recap.current.recordedDays, 1)
        XCTAssertEqual(recap.days.count, 31)
        XCTAssertEqual(recap.days.first?.totals.distance, 2_400)
        XCTAssertFalse(recap.days[1].isFuture)
        XCTAssertTrue(recap.days[2].isFuture)
        XCTAssertEqual(recap.days.reduce(0) { $0 + $1.totals.distance }, recap.current.distance)
        let spanningWeek = try XCTUnwrap(PeriodDriveRecap(drives: [old, new], period: .week,
                                                              now: now, calendar: calendar))
        XCTAssertEqual(spanningWeek.current.tripCount, 2)
        XCTAssertEqual(spanningWeek.current.recordedDays, 2)
        XCTAssertEqual(spanningWeek.current.distance, 3_600)
        let december = try XCTUnwrap(PeriodDriveRecap(drives: [old, new], period: .month,
                                                         now: try recapDate("2027-01-01T05:59:59Z"), calendar: calendar))
        // Neither is complete before this cutoff.
        XCTAssertEqual(december.current.tripCount, 0)
    }

    func testRecapWeekMatchingWallTimeAcrossDaylightSaving() throws {
        let calendar = try recapCalendar()
        // Sunday March 8, 2026, noon CDT. Last Sunday was noon CST.
        let now = try recapDate("2026-03-08T17:00:00Z")
        let preceding = drive(at: try recapDate("2026-03-01T17:30:00Z"), distance: 1_500)
        let tooLate = drive(at: try recapDate("2026-03-01T18:30:00Z"), distance: 2_500)
        let current = drive(at: try recapDate("2026-03-08T15:00:00Z"), distance: 3_500)
        let recap = try XCTUnwrap(PeriodDriveRecap(drives: [current, preceding, tooLate], period: .week,
                                                     now: now, calendar: calendar))
        XCTAssertEqual(recap.interval.start, try recapDate("2026-03-02T06:00:00Z"))
        XCTAssertEqual(recap.interval.end, try recapDate("2026-03-09T05:00:00Z"))
        XCTAssertEqual(recap.comparisonInterval.end, try recapDate("2026-03-01T18:00:00Z"))
        XCTAssertEqual(recap.previous.distance, 1_500)
        XCTAssertEqual(recap.current.distance, 3_500)
        XCTAssertEqual(recap.days.count, 7)
        XCTAssertEqual(recap.days.last?.totals.tripCount, 1)
        XCTAssertEqual(recap.days.last?.date, try recapDate("2026-03-08T06:00:00Z"))

        let sundayFirst = try XCTUnwrap(PeriodDriveRecap(drives: [], period: .week, now: now,
                                                           calendar: try recapCalendar(firstDay: 1)))
        XCTAssertEqual(sundayFirst.interval.start, try recapDate("2026-03-08T06:00:00Z"))
        XCTAssertEqual(sundayFirst.days.filter(\.isFuture).count, 6)
    }

    func testRecapComparisonCapsAtShorterLeapMonthEnd() throws {
        let calendar = try recapCalendar("UTC")
        let leapDay = drive(at: try recapDate("2024-02-29T22:00:00Z"), distance: 6_000)
        let marchStart = drive(at: try recapDate("2024-03-01T00:00:00Z"), distance: 4_000)
        let now = try recapDate("2024-03-31T12:00:00Z")
        let recap = try XCTUnwrap(PeriodDriveRecap(drives: [leapDay, marchStart], period: .month,
                                                     now: now, calendar: calendar))
        XCTAssertEqual(recap.comparisonInterval.start, try recapDate("2024-02-01T00:00:00Z"))
        XCTAssertEqual(recap.comparisonInterval.end, try recapDate("2024-03-01T00:00:00Z"))
        XCTAssertEqual(recap.previous.distance, 6_000)
        XCTAssertEqual(recap.current.distance, 4_000)
        XCTAssertEqual(recap.days.count, 31)
        let atMidnight = try XCTUnwrap(PeriodDriveRecap(drives: [leapDay, marchStart], period: .month,
                                                             now: try recapDate("2024-03-01T00:00:00Z"), calendar: calendar))
        XCTAssertEqual(atMidnight.comparisonInterval.duration, 0)
        XCTAssertEqual(atMidnight.previous.tripCount, 0)
        XCTAssertEqual(atMidnight.current.tripCount, 0)
    }

    func testRecapReconcilesDuplicatesCorruptionDeletionAndFutureSessions() throws {
        let calendar = try recapCalendar("UTC")
        let now = try recapDate("2026-12-18T12:00:00Z")
        let actual = drive(at: try recapDate("2026-12-16T12:00:00Z"), distance: 1_200)
        var edited = actual
        edited.title = "Rename only"
        let stationary = drive(at: try recapDate("2026-12-17T12:00:00Z"), distance: 0, moving: 0)
        let future = drive(at: try recapDate("2026-12-19T12:00:00Z"))
        let unfinished = drive(at: now.addingTimeInterval(-10))
        var corrupt = drive(at: now.addingTimeInterval(-600))
        corrupt.distance = .infinity
        var simultaneousConflict = actual
        simultaneousConflict.distance = 2_000
        let invalid = [stationary, future, unfinished, corrupt]
        let first = try XCTUnwrap(PeriodDriveRecap(drives: invalid + [actual, edited], period: .week,
                                                     now: now, calendar: calendar))
        XCTAssertEqual(first.current.tripCount, 1)
        XCTAssertEqual(first.current.distance, 1_200)
        XCTAssertEqual(first.current.recordedDays, 1)
        XCTAssertEqual(first, try XCTUnwrap(PeriodDriveRecap(drives: [edited, actual] + Array(invalid.reversed()),
                                                            period: .week, now: now, calendar: calendar)))
        let conflicted = try XCTUnwrap(PeriodDriveRecap(drives: [actual, simultaneousConflict], period: .week,
                                                          now: now, calendar: calendar))
        XCTAssertEqual(conflicted.current.tripCount, 0)
        let removed = try XCTUnwrap(PeriodDriveRecap(drives: invalid, period: .week, now: now, calendar: calendar))
        XCTAssertEqual(removed.current.tripCount, 0)
        XCTAssertEqual(removed.current.distance, 0)
        XCTAssertTrue(removed.days.allSatisfy { $0.totals.tripCount == 0 })
        XCTAssertEqual(removed.previous.tripCount, 0)
    }

}
