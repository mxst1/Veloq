import Foundation

/// SI units throughout. Negative Core Location accuracy values mean unavailable.
struct Fix {
    var time: Date
    var latitude: Double
    var longitude: Double
    var horizontalAccuracy: Double
    var speed: Double = -1
    var speedAccuracy: Double = -1
    var altitude: Double = 0
    var verticalAccuracy: Double = -1
    var course: Double = -1
    var courseAccuracy: Double = -1
}

/// Gravity-compensated magnitudes are independent of the phone's mounting axis.
struct MotionCheck {
    var time: Date
    var accelerationG: Double
    var rotationRate: Double
}

enum SpeedSource: String, Codable { case receiver, position }
struct TrackPoint: Codable, Identifiable {
    var id: Date { time }
    var time: Date
    var latitude: Double
    var longitude: Double
    var accuracy: Double
    var segment: Int
    var speed: Double?
    var source: SpeedSource?
    var altitude: Double?
    var course: Double?
    var acceleration: Double?
    var lateralG: Double?
    var distance: Double
    var movingSeconds: Double
    // Preserve receiver uncertainty for post-drive analysis. Never infer it for old data.
    var receiverSpeed: Double? = nil
    var receiverSpeedAccuracy: Double? = nil
}

struct TelemetryEngine {
    static let signalTimeout = 8.0
    private var last: TrackPoint?
    private var anchor: TrackPoint?
    private(set) var displaySpeed: Double?
    private var segment: Int
    init(segment: Int = 0) { self.segment = segment }

    mutating func ingest(_ fix: Fix, now: Date, motion: MotionCheck? = nil) -> TrackPoint? {
        let age = now.timeIntervalSince(fix.time)
        guard (-1...Self.signalTimeout).contains(age),
              (-90...90).contains(fix.latitude), (-180...180).contains(fix.longitude),
              (0...35).contains(fix.horizontalAccuracy) else { return nil }
        let dt = last.map { fix.time.timeIntervalSince($0.time) } ?? 0
        if last != nil && dt <= 0 { return nil }
        if dt > Self.signalTimeout {
            last = nil
            anchor = nil
            displaySpeed = nil
            segment += 1
        }
        let receiverOK = (0...85).contains(fix.speed) && (0...3).contains(fix.speedAccuracy)
        var speed: Double? = receiverOK ? fix.speed : nil
        var source: SpeedSource? = receiverOK ? .receiver : nil
        var distance = 0.0
        var movingSeconds = 0.0
        let anchorTime = anchor.map { fix.time.timeIntervalSince($0.time) } ?? 0
        if let previous = last {
            let step = Self.meters(previous, fix)
            guard step <= 85 * dt + max(previous.accuracy, fix.horizontalAccuracy) else { return nil }
            // A jumped coordinate can still imply a physically possible highway speed.
            // Cross-check it against two independent receiver velocity readings.
            if previous.source == .receiver, let prior = previous.speed, let current = speed {
                let uncertainty = 2 * hypot(previous.accuracy, fix.horizontalAccuracy)
                let upperTravel = max(prior, current) * dt + 2 * dt * dt + uncertainty
                if step > upperTravel { return nil }
            }
            if let prior = previous.speed, let current = speed, abs(current - prior) > 12 * dt + fix.speedAccuracy + 2 {
                speed = nil
                source = nil
            }
        }
        if let base = anchor, anchorTime > 0 {
            let displacement = Self.meters(base, fix)
            let noise = max(3, hypot(base.accuracy, fix.horizontalAccuracy))
            if speed == nil && displacement > 2 * noise && anchorTime <= Self.signalTimeout {
                let estimate = displacement / anchorTime
                if estimate <= 85 { speed = estimate; source = .position }
            }
            if let v = speed, v >= 1.2 || (last?.speed ?? 0) >= 1.2 {
                // Receiver velocity confirms motion even when a 1 Hz step is inside the error circle.
                // Accumulate the chord only after it clears that circle, to limit distance inflation.
                if displacement >= noise && displacement <= 85 * anchorTime {
                    distance = displacement
                }
                if let prior = last?.speed, (prior >= 1.2) != (v >= 1.2) {
                    // Interpolate the crossing of the stationary band on starts and stops.
                    movingSeconds = dt * min(1, (max(prior, v) - 1.2) / abs(v - prior))
                } else { movingSeconds = dt }
            }
        }
        if let v = speed, v < 1.2 { speed = 0 }
        let heading = (0..<360).contains(fix.course) && (0...30).contains(fix.courseAccuracy) && (speed ?? 0) >= 2
            ? fix.course : nil
        let altitude = (0...15).contains(fix.verticalAccuracy) && fix.altitude.isFinite ? fix.altitude : nil
        var acceleration: Double?
        var lateral: Double?
        if let previous = last, let v = speed, let prior = previous.speed,
           source == .receiver, previous.source == .receiver, (0.35...3).contains(dt) {
            let a = (v - prior) / dt
            if abs(a) <= 12 { acceleration = a }
            if let heading, let old = previous.course {
                let turn = (heading - old + 540).truncatingRemainder(dividingBy: 360) - 180
                let g = (v + prior) / 2 * turn * .pi / 180 / dt / 9.80665
                if abs(g) <= 1.4 { lateral = g }
            }
            if let m = motion, abs(m.time.timeIntervalSince(fix.time)) < 1 {
                let estimate = hypot((acceleration ?? 0) / 9.80665, lateral ?? 0)
                if m.rotationRate > 1.4 || abs(m.accelerationG - estimate) > 0.45 {
                    acceleration = nil
                    lateral = nil
                }
            }
        }
        // Keep repeated stationary fixes at the parked position. Raw jitter should
        // neither draw a zigzag on the map nor advance the odometer.
        let parked = speed == 0 && last?.speed == 0
        let point = TrackPoint(time: fix.time, latitude: parked ? last!.latitude : fix.latitude,
                               longitude: parked ? last!.longitude : fix.longitude,
                               accuracy: fix.horizontalAccuracy, segment: segment, speed: speed, source: source,
                               altitude: altitude, course: heading, acceleration: acceleration, lateralG: lateral,
                               distance: distance, movingSeconds: movingSeconds,
                               receiverSpeed: source == .receiver ? fix.speed : nil,
                               receiverSpeedAccuracy: source == .receiver ? fix.speedAccuracy : nil)
        if anchor == nil || distance > 0 || speed == 0 || (speed == nil && anchorTime >= Self.signalTimeout) { anchor = point }
        if let v = speed {
            let alpha = 1 - exp(-dt / 0.65)
            displaySpeed = v == 0 ? 0 : displaySpeed.map { $0 + alpha * (v - $0) } ?? v
        } else { displaySpeed = nil }
        last = point
        return point
    }

    private static func meters(_ a: TrackPoint, _ b: Fix) -> Double {
        let rad = Double.pi / 180
        let h = pow(sin((b.latitude - a.latitude) * rad / 2), 2)
            + cos(a.latitude * rad) * cos(b.latitude * rad) * pow(sin((b.longitude - a.longitude) * rad / 2), 2)
        return 12_742_000 * asin(sqrt(min(1, max(0, h))))
    }
}

