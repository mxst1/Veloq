import Foundation
import SQLite3

struct StoreFailure: LocalizedError {
    let detail: String
    var errorDescription: String? { detail }
}

/// One owner on the app's main actor. Each accepted sample and its summary share a transaction.
final class Logbook {
    private var db: OpaquePointer?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private enum Value { case text(String), blob(Data), integer(Int64) }
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(url: URL) throws {
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            throw StoreFailure(detail: "Could not open the drive log.")
        }
        sqlite3_busy_timeout(db, 2000)
        try execute("PRAGMA foreign_keys=ON")
        try execute("PRAGMA journal_mode=WAL")
        var version = 0
        try rows("PRAGMA user_version") { version = Int(sqlite3_column_int($0, 0)) }
        guard version <= 2 else { throw StoreFailure(detail: "This log was saved by a newer version of Veloq.") }
        try transaction {
            if version < 1 {
                try execute("CREATE TABLE drives(id TEXT PRIMARY KEY, active INTEGER NOT NULL, payload BLOB NOT NULL)")
                try execute("CREATE UNIQUE INDEX one_session ON drives(active) WHERE active=1")
                try execute("CREATE TABLE points(seq INTEGER PRIMARY KEY, drive TEXT NOT NULL REFERENCES drives(id) ON DELETE CASCADE, payload BLOB NOT NULL)")
                try execute("CREATE INDEX route_order ON points(drive,seq)")
                try execute("PRAGMA user_version=1")
            }
            if version < 2 {
                try execute("CREATE TABLE vehicles(id TEXT PRIMARY KEY, payload BLOB NOT NULL)")
                try execute("PRAGMA user_version=2")
            }
        }
    }
    deinit { sqlite3_close(db) }

    func save(_ drive: Drive, point: TrackPoint? = nil) throws {
        try transaction {
            try execute("""
                INSERT INTO drives(id,active,payload) VALUES(?,?,?)
                ON CONFLICT(id) DO UPDATE SET active=excluded.active,payload=excluded.payload
                """, [.text(drive.id.uuidString), .integer(drive.state == .finished ? 0 : 1), .blob(try encoder.encode(drive))])
            if let point {
                try execute("INSERT INTO points(drive,payload) VALUES(?,?)",
                            [.text(drive.id.uuidString), .blob(try encoder.encode(point))])
            }
        }
    }
    func drives(active: Bool) throws -> [Drive] {
        let result: [Drive] = try objects("SELECT payload FROM drives WHERE active=?", [.integer(active ? 1 : 0)])
        return result.sorted { $0.started > $1.started }
    }
    func points(for id: UUID) throws -> [TrackPoint] {
        try objects("SELECT payload FROM points WHERE drive=? ORDER BY seq", [.text(id.uuidString)])
    }
    func deleteDrive(_ id: UUID) throws { try execute("DELETE FROM drives WHERE id=?", [.text(id.uuidString)]) }
    func vehicles() throws -> [Vehicle] { try objects("SELECT payload FROM vehicles ORDER BY rowid") }
    private func vehicle(_ id: UUID) throws -> Vehicle? {
        let matches: [Vehicle] = try objects("SELECT payload FROM vehicles WHERE id=?", [.text(id.uuidString)])
        return matches.first
    }
    func save(_ vehicle: Vehicle) throws {
        if let message = vehicle.garageValidationMessage { throw StoreFailure(detail: message) }
        if let photo = vehicle.photo, photo.count > GarageValidation.maxNewPhotoBytes {
            // Never discard an older saved photo just because the new editor now
            // caps imports. New/replaced images, however, must already have been
            // downsampled and encoded locally before writing to this payload.
            guard try self.vehicle(vehicle.id)?.photo == photo else {
                throw StoreFailure(detail: "Vehicle photo is too large. Choose a smaller photo.")
            }
        }
        try execute("INSERT INTO vehicles VALUES(?,?) ON CONFLICT(id) DO UPDATE SET payload=excluded.payload",
                    [.text(vehicle.id.uuidString), .blob(try encoder.encode(vehicle))])
    }
    /// The profile editor does not own service records. Preserve the current
    /// log when saving a value-type copy created before a maintenance edit.
    @discardableResult
    func saveVehicleProfile(_ vehicle: Vehicle) throws -> Vehicle {
        try transaction {
            var updated = vehicle
            if let current = try self.vehicle(vehicle.id) {
                updated.maintenanceEntries = current.maintenanceEntries
            }
            try save(updated)
            return updated
        }
    }
    @discardableResult
    func saveMaintenance(_ entry: MaintenanceEntry, for vehicleID: UUID) throws -> Vehicle {
        try transaction {
            guard var current = try vehicle(vehicleID) else { throw StoreFailure(detail: "This vehicle is no longer in the garage.") }
            var normalized = entry
            normalized.title = normalized.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard normalized.isValid else { throw StoreFailure(detail: "Enter a valid maintenance title, date, odometer and notes.") }
            var entries = current.maintenance
            if let existing = entries.firstIndex(where: { $0.id == normalized.id }) { entries[existing] = normalized }
            else { entries.append(normalized) }
            current.maintenance = entries
            try save(current)
            return current
        }
    }
    @discardableResult
    func removeMaintenance(_ entryID: UUID, for vehicleID: UUID) throws -> Vehicle {
        try transaction {
            guard var current = try vehicle(vehicleID) else { throw StoreFailure(detail: "This vehicle is no longer in the garage.") }
            let remaining = current.maintenance.filter { $0.id != entryID }
            guard remaining.count != current.maintenance.count else { throw StoreFailure(detail: "This service record was already removed.") }
            current.maintenance = remaining
            try save(current)
            return current
        }
    }
    func deleteVehicle(_ id: UUID) throws { try execute("DELETE FROM vehicles WHERE id=?", [.text(id.uuidString)]) }

    private func objects<T: Decodable>(_ query: String, _ values: [Value] = []) throws -> [T] {
        var result = [T]()
        try rows(query, values) { statement in
            guard let bytes = sqlite3_column_blob(statement, 0) else { throw StoreFailure(detail: "Missing record data.") }
            let data = Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 0)))
            result.append(try decoder.decode(T.self, from: data))
        }
        return result
    }
    private func transaction<T>(_ action: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE")
        do {
            let result = try action()
            try execute("COMMIT")
            return result
        }
        catch { try? execute("ROLLBACK"); throw error }
    }
    private func execute(_ query: String, _ values: [Value] = []) throws { try rows(query, values) { _ in } }
    private func rows(_ query: String, _ values: [Value] = [], _ visit: (OpaquePointer) throws -> Void) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK, let statement else { throw failure() }
        defer { sqlite3_finalize(statement) }
        for (index, value) in values.enumerated() {
            let key = Int32(index + 1)
            let status: Int32
            switch value {
            case .integer(let number): status = sqlite3_bind_int64(statement, key, number)
            case .text(let text): status = sqlite3_bind_text(statement, key, text, -1, transient)
            case .blob(let data):
                status = data.withUnsafeBytes { sqlite3_bind_blob(statement, key, $0.baseAddress, Int32($0.count), transient) }
            }
            guard status == SQLITE_OK else { throw failure() }
        }
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: try visit(statement)
            case SQLITE_DONE: return
            default: throw failure()
            }
        }
    }
    private func failure() -> StoreFailure { StoreFailure(detail: String(cString: sqlite3_errmsg(db))) }
}

