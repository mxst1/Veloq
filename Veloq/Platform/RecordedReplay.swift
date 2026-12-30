#if DEBUG
import Foundation

/// Replays accepted coordinates from a saved drive at their original cadence.
struct RecordedReplay {
    let points: [TrackPoint]
    private var cursor = 0
    private var due: Date?
    init(points: [TrackPoint]) { self.points = points }
    mutating func resume(at date: Date) { due = date }
    var finished: Bool { cursor == points.count }

    mutating func next(at now: Date) -> Fix? {
        guard !finished, let time = due, time <= now else { return nil }
        let point = points[cursor]
        cursor += 1
        if cursor < points.count {
            let next = points[cursor]
            let interval = max(0.01, next.time.timeIntervalSince(point.time))
            let gap = TelemetryEngine.signalTimeout + 1
            due = time.addingTimeInterval(next.segment == point.segment ? min(interval, gap) : gap)
        }
        // Position estimates are re-derived by the filter. Only restored receiver
        // measurements are passed in as GPS velocities.
        return Fix(time: time, latitude: point.latitude, longitude: point.longitude,
                   horizontalAccuracy: point.accuracy, speed: point.source == .receiver ? point.speed ?? -1 : -1,
                   speedAccuracy: point.source == .receiver ? 1 : -1,
                   altitude: point.altitude ?? 0, verticalAccuracy: point.altitude == nil ? -1 : 5,
                   course: point.course ?? -1, courseAccuracy: point.course == nil ? -1 : 5)
    }
}
#endif

