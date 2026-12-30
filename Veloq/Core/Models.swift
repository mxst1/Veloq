import Foundation

struct Vehicle: Codable, Identifiable, Equatable {
    var id = UUID()
    var make = ""
    var model = ""
    var year = ""
    var nickname = ""
    var trim = ""
    var kind = ""
    var engine = ""
    var power = ""
    var torque = ""
    var drivetrain = ""
    var transmission = ""
    var fuel = ""
    var modifications = ""
    var color = ""
    var photo: Data?
    var name: String { nickname.isEmpty ? [make, model].filter { !$0.isEmpty }.joined(separator: " ") : nickname }
}

enum DriveState: String, Codable { case recording, paused, finished }

struct Drive: Codable, Identifiable, Hashable {
    var id = UUID()
    var vehicleID: UUID?
    var vehicleName = ""
    var started: Date
    var checkpoint: Date
    var ended: Date?
    var state = DriveState.recording
    var seconds: Double = 0
    var moving: Double = 0
    var distance: Double = 0
    var peak: Double?
    var climb: Double = 0
    var elevationAnchor: Double?
    var hardestBrake: Double?
    var segment = 0
    var title = ""
    var notes = ""
    // Selected before recording. Nil for ordinary drives and all legacy records.
    var courseSession: Bool? = nil
    var name: String { title.isEmpty ? started.formatted(date: .abbreviated, time: .shortened) : title }
    var meanSpeed: Double? { moving > 0 ? distance / moving : nil }
    mutating func tick(_ time: Date) {
        guard time > checkpoint else { return }
        if state == .recording { seconds += time.timeIntervalSince(checkpoint) }
        checkpoint = time
    }
    mutating func append(_ p: TrackPoint) {
        tick(p.time)
        distance += p.distance
        moving += p.movingSeconds
        if let v = p.speed { peak = max(peak ?? 0, v) }
        if let a = p.acceleration { hardestBrake = max(hardestBrake ?? 0, max(0, -a)) }
        if p.segment != segment { elevationAnchor = nil }
        if let h = p.altitude, (p.speed ?? 0) >= 1.2 {
            if let base = elevationAnchor {
                if abs(h - base) >= 5 { climb += max(0, h - base); elevationAnchor = h }
            } else { elevationAnchor = h }
        } else { elevationAnchor = nil }
        segment = p.segment
    }
}

enum UnitSystem: String, Codable, CaseIterable {
    case metric, imperial
    var speedLabel: String { self == .metric ? "km/h" : "mph" }
    var distanceLabel: String { self == .metric ? "km" : "mi" }
    var heightLabel: String { self == .metric ? "m" : "ft" }
    func speed(_ si: Double) -> Double { si * (self == .metric ? 3.6 : 2.2369362921) }
    func length(_ si: Double) -> Double { si / (self == .metric ? 1000 : 1609.344) }
    func height(_ si: Double) -> Double { si * (self == .metric ? 1 : 3.28084) }
}

struct DriverStats {
    let drives: [Drive]
    var distance: Double { drives.reduce(0) { $0 + $1.distance } }
    var seconds: Double { drives.reduce(0) { $0 + $1.seconds } }
    var climb: Double { drives.reduce(0) { $0 + $1.climb } }
    var peak: Double? { drives.compactMap(\.peak).max() }
    var averageDistance: Double { drives.isEmpty ? 0 : distance / Double(drives.count) }
    var days: Set<Date> {
        Set(drives.filter { $0.distance >= 100 }.map { Calendar.current.startOfDay(for: $0.started) })
    }
    var xp: Int { days.count * 25 }
    var level: Int { 1 + xp / 100 }
}

