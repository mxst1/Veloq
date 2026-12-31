import Foundation

/// A bounded, local-only presentation of already recorded totals. This type
/// cannot contain routes, speeds, identities, vehicle labels or performance.
struct DriveActivitySummary: Equatable {
    static let minimumUpdateInterval: Double = 15
    static let staleInterval: Double = 30
    private static let maximumDisplaySeconds: Double = 90 * 24 * 60 * 60

    let phase: DriveState
    let elapsedSeconds: Int
    let elapsedAnchor: Date?
    let distanceText: String
    let updatedAt: Date

    static func canStart(drive: Drive, optedIn: Bool, realRecorder: Bool,
                         foreground: Bool, systemAllowed: Bool) -> Bool {
        optedIn && realRecorder && foreground && systemAllowed &&
            drive.state == .recording && drive.courseSession != true
    }

    init?(drive: Drive, units: UnitSystem, now: Date,
          locale: Locale = .current) {
        guard drive.courseSession != true,
              drive.seconds.isFinite, (0...Self.maximumDisplaySeconds).contains(drive.seconds),
              drive.distance.isFinite, (0...40_000_000).contains(drive.distance),
              GarageValidation.date(now) else { return nil }
        phase = drive.state
        elapsedSeconds = Int(drive.seconds.rounded(.down))
        // The widget may animate this value only while recording and before the
        // stale date. Paused/final states always show a frozen elapsed total.
        elapsedAnchor = drive.state == .recording ? now.addingTimeInterval(-Double(elapsedSeconds)) : nil
        let distance = units.length(drive.distance).formatted(
            .number.locale(locale).precision(.fractionLength(1))
        )
        distanceText = distance + " " + units.distanceLabel
        updatedAt = now
    }

    var staleAt: Date { updatedAt.addingTimeInterval(Self.staleInterval) }

    /// Use system uptime, not the user's wall clock, to rate limit ordinary
    /// updates. Lifecycle transitions can bypass the cadence exactly once.
    static func shouldPublish(lastUptime: Double?, nowUptime: Double, transition: Bool = false) -> Bool {
        guard nowUptime.isFinite, nowUptime >= 0 else { return false }
        if transition { return true }
        guard let lastUptime else { return true }
        guard lastUptime.isFinite, nowUptime >= lastUptime else { return false }
        return nowUptime - lastUptime >= minimumUpdateInterval
    }
}
