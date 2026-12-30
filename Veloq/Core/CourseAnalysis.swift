import Foundation

/// Post-session estimates only. No callbacks to the cockpit, rankings or network.
enum CourseAnalysis {
    struct Window: Equatable {
        let earliest: Double
        let latest: Double
    }
    struct Run: Identifiable {
        var id: Date { start }
        let start: Date
        var sixty: Window?
        var quarter: Window?
    }
    private struct Attempt {
        var start: TrackPoint, moving: Date
        var belowSixty: Date, belowQuarter: Date
        var result: Run
        var heading: (Double, Double)?
        var straight = true
        var mayHaveReachedSixty = false, mayHaveReachedQuarter = false
    }
    static func runs(drive: Drive, points: [TrackPoint]) -> [Run] {
        guard drive.state == .finished, drive.courseSession == true else { return [] }
        let targetSpeed = 26.8224, targetDistance = 402.336
        var results: [Run] = [], attempt: Attempt?, prior: TrackPoint?
        var firstStill: Date?, lastStill: TrackPoint?, stillCount = 0
        func finish() {
            if let r = attempt?.result, r.sixty != nil || r.quarter != nil { results.append(r) }
            attempt = nil
        }
        func reset() { finish(); firstStill = nil; lastStill = nil; stillCount = 0 }
        func window(_ a: Attempt, below: Date, above: Date) -> Window? {
            let low = below.timeIntervalSince(a.moving), high = above.timeIntervalSince(a.start.time)
            // Suppress wide intervals rather than pretending a phone is a timing gate.
            guard low > 0, high >= low, high - low <= 4.5 else { return nil }
            return Window(earliest: floor(low * 10) / 10, latest: ceil(high * 10) / 10)
        }
        for p in points {
            guard p.source == .receiver, let speed = p.receiverSpeed, (0...85).contains(speed),
                  let uncertainty = p.receiverSpeedAccuracy, (0...1).contains(uncertainty),
                  (0...8).contains(p.accuracy), (-90...90).contains(p.latitude),
                  (-180...180).contains(p.longitude), p.time.timeIntervalSince1970.isFinite else {
                reset(); prior = nil; continue
            }
            if let previous = prior {
                let dt = p.time.timeIntervalSince(previous.time)
                if p.segment != previous.segment || dt <= 0 || dt > 1.5 { reset() }
            }
            prior = p
            if speed <= 0.3 && uncertainty <= 0.65 {
                finish()
                firstStill = firstStill ?? p.time
                lastStill = p
                stillCount += 1
                continue
            }
            if attempt == nil {
                guard let still = lastStill, let first = firstStill, stillCount >= 3,
                      still.time.timeIntervalSince(first) >= 1.5,
                      p.time.timeIntervalSince(still.time) <= 2 else { reset(); continue }
                guard speed - uncertainty >= 1.2 else { continue }
                attempt = Attempt(start: still, moving: p.time, belowSixty: still.time,
                                  belowQuarter: still.time, result: Run(start: still.time))
                firstStill = nil; lastStill = nil; stillCount = 0
            }
            guard var a = attempt else { continue }
            if p.time.timeIntervalSince(a.start.time) > 90 { reset(); continue }
            if a.result.sixty == nil {
                if speed + uncertainty < targetSpeed && !a.mayHaveReachedSixty {
                    a.belowSixty = p.time
                } else if speed + uncertainty >= targetSpeed {
                    a.mayHaveReachedSixty = true
                    if speed - uncertainty >= targetSpeed {
                        a.result.sixty = window(a, below: a.belowSixty, above: p.time)
                    }
                }
            }
            // Local tangent plane is sufficient at this scale; wrap the antimeridian.
            let rad = Double.pi / 180
            let east = ((p.longitude - a.start.longitude + 540).truncatingRemainder(dividingBy: 360) - 180)
                * rad * 6_371_000 * cos((p.latitude + a.start.latitude) * rad / 2)
            let north = (p.latitude - a.start.latitude) * rad * 6_371_000
            let distance = hypot(east, north), error = p.accuracy + a.start.accuracy
            if a.heading == nil && distance > 50 { a.heading = (east / distance, north / distance) }
            if let (x, y) = a.heading {
                let lateral = abs(east * y - north * x)
                if lateral > error + 4 + distance * 0.09 || east * x + north * y < 0 { a.straight = false }
            }
            if a.straight && a.result.quarter == nil {
                if distance + error < targetDistance && !a.mayHaveReachedQuarter {
                    a.belowQuarter = p.time
                } else if distance + error >= targetDistance {
                    a.mayHaveReachedQuarter = true
                    if distance - error >= targetDistance {
                        a.result.quarter = window(a, below: a.belowQuarter, above: p.time)
                    }
                }
            }
            attempt = a
            if a.result.sixty != nil && a.result.quarter != nil { finish() }
        }
        finish()
        return results
    }
}
