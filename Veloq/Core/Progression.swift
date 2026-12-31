import Foundation

/// A retrospective of actual saved records, not a reward system for driving faster,
/// farther on purpose, or keeping a consecutive-day streak. Nothing is persisted
/// separately from the logbook, so deletions and edits immediately reconcile it.
struct RecordedDriveTotals: Equatable {
    let tripCount: Int
    let distance: Double      // metres
    let seconds: Double       // recording time, excluding pauses
    let moving: Double        // measured moving time
    let climb: Double         // metres
    let recordedDays: Int     // distinct start dates in the supplied calendar

    var meanSpeed: Double? {
        guard moving > 0 else { return nil }
        let estimate = distance / moving
        return (0...85).contains(estimate) ? estimate : nil
    }
    var averageDistance: Double { tripCount > 0 ? distance / Double(tripCount) : 0 }

    fileprivate init(validDrives: [Drive], calendar: Calendar) {
        tripCount = validDrives.count
        // The snapshot sorts records before summing, keeping results independent of
        // repository iteration order (including floating-point addition order).
        distance = validDrives.reduce(0) { $0 + $1.distance }
        seconds = validDrives.reduce(0) { $0 + $1.seconds }
        moving = validDrives.reduce(0) { $0 + $1.moving }
        climb = validDrives.reduce(0) { $0 + $1.climb }
        recordedDays = Set(validDrives.map { calendar.startOfDay(for: $0.started) }).count
    }
}

struct VehicleDriveStats: Identifiable, Equatable {
    let id: UUID
    let name: String
    let isArchived: Bool
    let totals: RecordedDriveTotals
    var isInGarage: Bool { !isArchived }
}

struct DriveAchievement: Identifiable, Equatable {
    let id: String
    let title: String
    let detail: String
    let symbol: String
    let current: Int
    let target: Int
    var fraction: Double { min(1, Double(current) / Double(target)) }
    var isUnlocked: Bool { current >= target }

    fileprivate init(_ id: String, _ title: String, _ detail: String, _ symbol: String, current: Int, target: Int) {
        self.id = id
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.current = min(target, max(0, current))
        self.target = target
    }
}

struct ProgressionSnapshot {
    let totals: RecordedDriveTotals
    let thisMonth: RecordedDriveTotals
    let vehicleStats: [VehicleDriveStats]
    let unassignedTotals: RecordedDriveTotals
    let achievements: [DriveAchievement]

    var unlockedCount: Int { achievements.lazy.filter(\.isUnlocked).count }
    // Finite milestones, not repeatable XP per trip/day or a live objective.
    var xp: Int { unlockedCount * 100 }
    var level: Int { 1 + unlockedCount / 3 }
    var xpWithinLevel: Int { unlockedCount == achievements.count ? 300 : xp % 300 }
    var xpToLevel: Int { unlockedCount == achievements.count ? 0 : 300 - xpWithinLevel }
    var levelProgress: Double { unlockedCount == achievements.count ? 1 : Double(xpWithinLevel) / 300 }

    init(drives: [Drive], vehicles: [Vehicle] = [], now: Date = Date()) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let recorded = Self.uniqueRecords(drives)
        let total = RecordedDriveTotals(validDrives: recorded, calendar: calendar)
        totals = total
        if Self.validDate(now), let month = calendar.dateInterval(of: .month, for: now) {
            thisMonth = RecordedDriveTotals(validDrives: recorded.filter {
                $0.started >= month.start && $0.started < month.end
            }, calendar: calendar)
        } else {
            thisMonth = RecordedDriveTotals(validDrives: [], calendar: calendar)
        }
        let assigned = Dictionary(grouping: recorded.filter { $0.vehicleID != nil }) { $0.vehicleID! }
        unassignedTotals = RecordedDriveTotals(validDrives: recorded.filter { $0.vehicleID == nil }, calendar: calendar)

        // A removed garage entry doesn't erase the historic vehicle or its drives.
        // A newly added vehicle with the same name has a different UUID.
        let garage = Dictionary(grouping: vehicles, by: \.id).mapValues { duplicates in
            duplicates.map(\.name).map(Self.cleanName).filter { !$0.isEmpty }.min() ?? "Vehicle"
        }
        vehicleStats = Set(garage.keys).union(assigned.keys).sorted { a, b in
            let aArchived = garage[a] == nil, bArchived = garage[b] == nil
            if aArchived != bArchived { return !aArchived }
            return a.uuidString < b.uuidString
        }.map { id in
            let local = assigned[id] ?? []
            let latestName = local.lazy.map { Self.cleanName($0.vehicleName) }.first { !$0.isEmpty }
            let name = garage[id] ?? latestName ?? "Former vehicle"
            return VehicleDriveStats(id: id, name: name, isArchived: garage[id] == nil,
                                     totals: RecordedDriveTotals(validDrives: local, calendar: calendar))
        }

        // Keep these IDs and thresholds stable. Progress is calculated in SI units
        // so switching miles/km cannot unlock or revoke a milestone. No performance
        // rankings, speed or acceleration awards, streaks, or region claims.
        func kilometres(_ target: Int) -> Int { Int(min(Double(target), total.distance / 1_000)) }
        achievements = [
            DriveAchievement("first-outing", "First outing", "1 recorded trip", "flag", current: total.tripCount, target: 1),
            DriveAchievement("first-vehicle", "On the logbook", "1 vehicle with a recorded trip", "car.side", current: assigned.count, target: 1),
            DriveAchievement("five-outings", "The collection", "5 recorded trips", "book.closed", current: total.tripCount, target: 5),
            DriveAchievement("three-recorded-days", "Across the days", "3 recorded UTC dates, not necessarily consecutive", "calendar", current: total.recordedDays, target: 3),
            DriveAchievement("ten-recorded-days", "Pages of the journey", "10 recorded UTC dates, not necessarily consecutive", "calendar.badge.clock", current: total.recordedDays, target: 10),
            DriveAchievement("ten-km", "Road journal", "10 km in recorded trips", "road.lanes", current: kilometres(10), target: 10),
            DriveAchievement("hundred-km", "Hundred on record", "100 km in recorded trips", "signpost.right", current: kilometres(100), target: 100),
            DriveAchievement("five-hundred-km", "The long archive", "500 km in recorded trips", "map", current: kilometres(500), target: 500),
            DriveAchievement("two-vehicles", "Different wheels", "2 different vehicles with recorded trips", "car.2", current: assigned.count, target: 2)
        ]
    }

    /// Finished is necessary but not sufficient: a saved empty session (no usable
    /// GPS, stationary) is still in History; it is not a measured trip. Validate
    /// summaries before counting; no route file, UI state, or external service.
    static func isRecordedTrip(_ drive: Drive) -> Bool {
        guard drive.state == .finished, let end = drive.ended,
              validDate(drive.started), validDate(drive.checkpoint), validDate(end),
              end > drive.started, drive.checkpoint >= drive.started,
              drive.checkpoint.timeIntervalSince(end) <= 1,
              drive.seconds.isFinite, drive.seconds > 0,
              drive.moving.isFinite, drive.moving > 0,
              drive.distance.isFinite, drive.distance > 0,
              drive.climb.isFinite, drive.climb >= 0 else { return false }
        // The receiver can accept a fix up to one second ahead of the clock;
        // tolerate that explicitly, not truly impossible duration/distance data.
        let duration = end.timeIntervalSince(drive.started)
        return drive.seconds <= duration + 1.001 && drive.moving <= drive.seconds + 0.001
            && drive.distance <= 85 * drive.seconds + 0.001
            && drive.climb <= 85 * duration + 500 // grossly corrupt altitude totals
    }

    fileprivate static func validDate(_ date: Date) -> Bool {
        // Bound Foundation calendar operations to civil dates (years 1...9999).
        (-62_135_596_800...253_402_300_799).contains(date.timeIntervalSince1970)
    }

    fileprivate static func uniqueRecords(_ drives: [Drive]) -> [Drive] {
        Dictionary(grouping: drives.filter(isRecordedTrip), by: \.id).values.compactMap { copies -> Drive? in
            // Database IDs are unique. Duplicate snapshots can only represent the
            // same measurement, possibly with edited notes/title/name. Conflicting
            // valid measurements sharing an ID are ambiguous; don't inflate totals.
            guard let first = copies.min(by: { $0.vehicleName < $1.vehicleName }), copies.allSatisfy({ d in
                d.started == first.started && d.checkpoint == first.checkpoint && d.ended == first.ended
                    && d.vehicleID == first.vehicleID && d.seconds == first.seconds && d.moving == first.moving
                    && d.distance == first.distance && d.climb == first.climb
            }) else { return nil }
            return first
        }.sorted {
            $0.started == $1.started ? $0.id.uuidString < $1.id.uuidString : $0.started > $1.started
        }
    }

    private static func cleanName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// One private vehicle's retrospective garage profile. This is a view over the
/// existing logbook, not a second mileage counter. Neither an entered odometer
/// nor service records are ever added to the GPS-measured drive distance.
struct VehicleGarageSnapshot {
    let totals: RecordedDriveTotals
    let history: [Drive]
    let achievements: [DriveAchievement]
    var unlockedCount: Int { achievements.lazy.filter(\.isUnlocked).count }

    init(vehicle: Vehicle, drives: [Drive]) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        // Validate and deduplicate the whole logbook first, not just this car:
        // conflicting copies of a drive assigned to two UUIDs count nowhere.
        let measured = ProgressionSnapshot.uniqueRecords(drives).filter { $0.vehicleID == vehicle.id }
        let total = RecordedDriveTotals(validDrives: measured, calendar: calendar)
        totals = total
        // Keep stationary or otherwise non-measured saved sessions accessible in
        // per-car history just as in History. Database rows have unique UUIDs;
        // reject ambiguous snapshot duplicates rather than showing them twice.
        history = Dictionary(grouping: drives.filter { $0.state == .finished }, by: \.id).values.compactMap { copies -> Drive? in
            guard copies.allSatisfy({ $0.vehicleID == vehicle.id && ProgressionSnapshot.validDate($0.started) }),
                  let first = copies.min(by: {
                      if $0.title != $1.title { return $0.title < $1.title }
                      if $0.notes != $1.notes { return $0.notes < $1.notes }
                      return $0.vehicleName < $1.vehicleName
                  }), copies.allSatisfy({ candidate in
                      var normalized = candidate
                      normalized.title = first.title
                      normalized.notes = first.notes
                      normalized.vehicleName = first.vehicleName
                      return normalized == first
                  }) else { return nil }
            return first
        }.sorted {
            $0.started == $1.started ? $0.id.uuidString < $1.id.uuidString : $0.started > $1.started
        }
        let recordedService = Set(vehicle.maintenance.filter(\.isValid).map(\.id)).count
        func kilometres(_ target: Int) -> Int { Int(min(Double(target), total.distance / 1_000)) }
        // No new speed records, competitive rank, streaks, live cues or
        // rewards. These simply describe milestones in saved private records.
        achievements = [
            DriveAchievement("garage-first-trip", "First outing", "1 recorded trip in this vehicle", "flag", current: total.tripCount, target: 1),
            DriveAchievement("garage-five-trips", "On the logbook", "5 recorded trips in this vehicle", "book.closed", current: total.tripCount, target: 5),
            DriveAchievement("garage-three-dates", "Across the days", "3 recorded UTC dates, not necessarily consecutive", "calendar", current: total.recordedDays, target: 3),
            DriveAchievement("garage-ten-km", "Road journal", "10 km in this vehicle's recorded trips", "road.lanes", current: kilometres(10), target: 10),
            DriveAchievement("garage-hundred-km", "Hundred on record", "100 km in this vehicle's recorded trips", "map", current: kilometres(100), target: 100),
            DriveAchievement("garage-service-entry", "Service journal", "1 saved service record", "wrench.and.screwdriver", current: recordedService, target: 1)
        ]
    }
}


/// Calendar recaps are deliberately separate from UTC lifetime milestones.
/// Each recap attributes a completed trip to the local date it started, so
/// an overnight drive appears once. Comparison periods use the same elapsed
/// calendar days and time; a shorter previous month is capped at its end.
enum DriveRecapPeriod: String, CaseIterable, Hashable {
    case week, month

    fileprivate var component: Calendar.Component {
        self == .week ? .weekOfYear : .month
    }
}

struct DriveRecapDay: Identifiable, Equatable {
    let date: Date
    let totals: RecordedDriveTotals
    let isFuture: Bool
    var id: Date { date }
}

struct PeriodDriveRecap: Equatable {
    let period: DriveRecapPeriod
    let interval: DateInterval
    let comparisonInterval: DateInterval
    let current: RecordedDriveTotals
    let previous: RecordedDriveTotals
    let days: [DriveRecapDay]

    init?(drives: [Drive], period: DriveRecapPeriod, now: Date = Date(), calendar: Calendar = .current) {
        guard ProgressionSnapshot.validDate(now),
              let active = calendar.dateInterval(of: period.component, for: now),
              active.start <= now, now < active.end,
              let priorAnchor = calendar.date(byAdding: period.component, value: -1, to: active.start),
              let prior = calendar.dateInterval(of: period.component, for: priorAnchor) else { return nil }

        // Use calendar arithmetic instead of fixed 86,400-second days, including
        // across a daylight-saving transition or variable-length month.
        let currentDay = calendar.startOfDay(for: now)
        let wallTime = calendar.dateComponents([.hour, .minute, .second], from: now)
        guard let elapsedDays = calendar.dateComponents([.day],
                from: calendar.startOfDay(for: active.start), to: currentDay).day,
              let priorDay = calendar.date(byAdding: .day, value: elapsedDays, to: prior.start),
              let hour = wallTime.hour, let minute = wallTime.minute, let second = wallTime.second else { return nil }
        let priorCutoff: Date
        if priorDay >= prior.end {
            // For example, March 31 has no matching day in February.
            priorCutoff = prior.end
        } else {
            // Match local wall-clock time instead of subtracting seconds.
            // If the older date skipped a DST hour, advance to its next valid
            // time. In a repeated hour choose the first occurrence.
            guard let matching = calendar.date(bySettingHour: hour, minute: minute, second: second,
                                              of: priorDay, matchingPolicy: .nextTime,
                                              repeatedTimePolicy: .first, direction: .forward),
                  let dayEnd = calendar.dateInterval(of: .day, for: priorDay)?.end else { return nil }
            priorCutoff = min(dayEnd, matching)
        }
        let comparableEnd = min(prior.end, max(prior.start, priorCutoff))
        let comparable = DateInterval(start: prior.start, end: comparableEnd)

        // Use the same validation and duplicate/conflict rejection as lifetime
        // totals. A completion in the future is not an actual recorded trip yet.
        let saved = ProgressionSnapshot.uniqueRecords(drives).filter { drive in
            guard let end = drive.ended else { return false }
            return end <= now
        }
        let currentRecords = saved.filter { $0.started >= active.start && $0.started < now }
        let previousRecords = saved.filter {
            $0.started >= comparable.start && $0.started < comparable.end
        }
        let byDay = Dictionary(grouping: currentRecords) { calendar.startOfDay(for: $0.started) }
        let today = calendar.startOfDay(for: now)
        var daily: [DriveRecapDay] = []
        var cursor = calendar.startOfDay(for: active.start)
        while cursor < active.end {
            // Standard calendar months have 28...31 days. A bounded guard also
            // protects against unexpected calendar arithmetic near date limits.
            guard daily.count < 32, let next = calendar.date(byAdding: .day, value: 1, to: cursor),
                  next > cursor else { return nil }
            daily.append(DriveRecapDay(date: cursor,
                                      totals: RecordedDriveTotals(validDrives: byDay[cursor] ?? [], calendar: calendar),
                                      isFuture: cursor > today))
            cursor = calendar.startOfDay(for: next)
            guard cursor > daily[daily.count - 1].date else { return nil }
        }

        self.period = period
        interval = active
        comparisonInterval = comparable
        current = RecordedDriveTotals(validDrives: currentRecords, calendar: calendar)
        previous = RecordedDriveTotals(validDrives: previousRecords, calendar: calendar)
        days = daily
    }
}
