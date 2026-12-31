import Foundation

/// All Garage details are local. Only the separate, explicitly published
/// SocialGarageVehicle label/make/model schema may leave the device.
enum GarageValidation {
    static let maxOdometerMeters = 10_000_000_000.0
    static let maxNotesCharacters = 2_000
    static let maxCustomSpecifications = 32
    static let maxMaintenanceEntries = 1_000
    static let maxNewPhotoBytes = 1_048_576

    static func odometer(_ value: Double?) -> Bool {
        value.map { $0.isFinite && (0...maxOdometerMeters).contains($0) } ?? true
    }
    static func text(_ value: String, min: Int, max: Int, multiline: Bool = false) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.unicodeScalars.count >= min && value.unicodeScalars.count <= max &&
            !value.unicodeScalars.contains { scalar in
                CharacterSet.controlCharacters.contains(scalar) &&
                    !(multiline && (scalar.value == 9 || scalar.value == 10 || scalar.value == 13))
            }
    }
    static func date(_ value: Date) -> Bool {
        // Keep date display/calendar operations within civil years 1...9999.
        (-62_135_596_800...253_402_300_799).contains(value.timeIntervalSince1970)
    }
}

struct VehicleSpecification: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = ""
    var value = ""
    var isValid: Bool {
        GarageValidation.text(name, min: 1, max: 60) &&
            GarageValidation.text(value, min: 1, max: 120)
    }
}

struct MaintenanceEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var title = ""
    var date = Date()
    var odometerMeters: Double? = nil
    var notes = ""
    var isValid: Bool {
        GarageValidation.text(title, min: 1, max: 80) &&
            GarageValidation.date(date) &&
            GarageValidation.odometer(odometerMeters) &&
            GarageValidation.text(notes, min: 0, max: GarageValidation.maxNotesCharacters, multiline: true)
    }
}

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
    // Optional framing preference, keeping the original image bytes intact.
    // Legacy payloads and unrecognized future values show the full-bleed card.
    var photoPresentation: String? = nil
    var fitsPhoto: Bool { photoPresentation == "fit" }
    // Optional stored fields are an additive JSON payload extension: a vehicle
    // written by older app versions decodes with nil here, without a DB rewrite.
    // The manual odometer is distinct from measured distance in recorded drives.
    var odometerMeters: Double? = nil
    var notes: String? = nil
    var customSpecifications: [VehicleSpecification]? = nil
    var maintenanceEntries: [MaintenanceEntry]? = nil
    var name: String { nickname.isEmpty ? [make, model].filter { !$0.isEmpty }.joined(separator: " ") : nickname }
    var privateNotes: String {
        get { notes ?? "" }
        set { notes = newValue.isEmpty ? nil : newValue }
    }
    var specifications: [VehicleSpecification] {
        get { customSpecifications ?? [] }
        set { customSpecifications = newValue.isEmpty ? nil : newValue }
    }
    var maintenance: [MaintenanceEntry] {
        get { (maintenanceEntries ?? []).sorted {
            $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date > $1.date
        } }
        set { maintenanceEntries = newValue.isEmpty ? nil : newValue }
    }
    var garageValidationMessage: String? {
        if !GarageValidation.odometer(odometerMeters) { return "Enter a valid nonnegative odometer reading." }
        if !GarageValidation.text(privateNotes, min: 0, max: GarageValidation.maxNotesCharacters, multiline: true) {
            return "Private notes must be 2,000 characters or fewer."
        }
        if specifications.count > GarageValidation.maxCustomSpecifications ||
            Set(specifications.map(\.id)).count != specifications.count ||
            !specifications.allSatisfy(\.isValid) {
            return "Use up to 32 complete custom specifications (name ≤ 60, value ≤ 120 characters)."
        }
        let records = maintenanceEntries ?? []
        if records.count > GarageValidation.maxMaintenanceEntries ||
            Set(records.map(\.id)).count != records.count ||
            !records.allSatisfy(\.isValid) {
            return "A maintenance record is incomplete or exceeds the garage limits."
        }
        return nil
    }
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
    // Detected trips stay active/paused and unassigned until the driver reviews.
    var automaticCandidate: Bool? = nil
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

