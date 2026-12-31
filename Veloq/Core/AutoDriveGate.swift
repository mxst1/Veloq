import Foundation

/// A motion-only start gate. No GPS or coordinates ever enter the idle watch.
struct AutoDriveGate {
    enum Decision: Equatable { case wait, start, expire }
    static let hold: TimeInterval = 12
    static let timeout: TimeInterval = 15 * 60
    let armedAt: TimeInterval
    let persistent: Bool
    private(set) var requiresDeparture: Bool
    private(set) var movingSince: TimeInterval?

    init(at seconds: TimeInterval, persistent: Bool = false, requiresDeparture: Bool = false) {
        armedAt = seconds
        self.persistent = persistent
        self.requiresDeparture = requiresDeparture
    }

    mutating func update(vehicleMoving: Bool, confirmedNonVehicle: Bool = false, at seconds: TimeInterval) {
        guard seconds.isFinite, seconds >= armedAt else { return }
        if confirmedNonVehicle { requiresDeparture = false }
        if vehicleMoving && !requiresDeparture {
            movingSince = movingSince ?? seconds
        } else {
            movingSince = nil
        }
    }
    mutating func resetWindow() { movingSince = nil }
    func decision(at seconds: TimeInterval, active: Bool) -> Decision {
        if !active || !seconds.isFinite || seconds < armedAt || (!persistent && seconds - armedAt >= Self.timeout) { return .expire }
        if let start = movingSince, seconds - start >= Self.hold { return .start }
        return .wait
    }
}

/// Pause a detected trip for human review only with sustained verified stops.
/// A missing or weak receiver fix, GPS dropout, walking estimate or traffic
/// light must not masquerade as a completed drive.
struct AutoDriveStopGate {
    static let hold: TimeInterval = 5 * 60
    static let maxGap: TimeInterval = TelemetryEngine.signalTimeout + 2
    static let signalReviewDelay: TimeInterval = 3 * 60
    static let maxCandidateDuration: TimeInterval = 8 * 60 * 60
    /// A lost receiver cannot be called a stop. Put the unconfirmed candidate
    /// into review instead, bounding sensor and storage use with no fresh fixes.
    static func needsReviewWithoutSignal(now: Date, acceptedSince: Date, latest: Date?) -> Bool {
        let reference = max(acceptedSince, latest ?? acceptedSince)
        return now.timeIntervalSince(reference) >= signalReviewDelay ||
            now.timeIntervalSince(acceptedSince) >= maxCandidateDuration
    }
    private var stationarySince: Date?
    private var lastFix: Date?

    mutating func observe(_ point: TrackPoint, now: Date) -> Bool {
        let age = now.timeIntervalSince(point.time)
        guard (0...TelemetryEngine.signalTimeout).contains(age) else {
            stationarySince = nil; lastFix = nil; return false
        }
        if let lastFix {
            let gap = point.time.timeIntervalSince(lastFix)
            if gap <= 0 { return false }
            if gap > Self.maxGap { stationarySince = nil }
        }
        lastFix = point.time
        guard point.source == .receiver, point.speed == 0, let v = point.receiverSpeed,
              let uncertainty = point.receiverSpeedAccuracy, (0...1).contains(uncertainty),
              (0...1.2).contains(v), v + uncertainty <= 1.5 else {
            stationarySince = nil; return false
        }
        stationarySince = stationarySince ?? point.time
        return stationarySince.map { point.time.timeIntervalSince($0) >= Self.hold } ?? false
    }
}

/// Save battery during ordinary background recording without degrading GPS
/// accuracy or suppressing receiver samples. Closed-course precision wins.
struct DriveSensorPolicy: Equatable {
    let motionInterval: TimeInterval
    let checkpointInterval: TimeInterval
    init(saverEnabled: Bool, background: Bool, lowPower: Bool, course: Bool) {
        let conserve = !course && saverEnabled && (background || lowPower)
        motionInterval = conserve ? 0.5 : 0.2
        checkpointInterval = conserve ? 15 : 5
    }
}
