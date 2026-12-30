import Foundation

/// A one-trip arm, never persisted. Elapsed values are monotonic clock seconds.
struct AutoDriveGate {
    enum Decision: Equatable { case wait, start, expire }
    static let hold: TimeInterval = 12
    static let timeout: TimeInterval = 15 * 60
    let armedAt: TimeInterval
    private(set) var movingSince: TimeInterval?

    init(at seconds: TimeInterval) { armedAt = seconds }
    mutating func update(vehicleMoving: Bool, at seconds: TimeInterval) {
        guard seconds >= armedAt else { return }
        if vehicleMoving { movingSince = movingSince ?? seconds } else { movingSince = nil }
    }
    func decision(at seconds: TimeInterval, active: Bool) -> Decision {
        if !active || seconds < armedAt || seconds - armedAt >= Self.timeout { return .expire }
        if let start = movingSince, seconds - start >= Self.hold { return .start }
        return .wait
    }
}
