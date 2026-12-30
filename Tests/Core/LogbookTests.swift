import XCTest
import SQLite3
@testable import VeloqCore

final class LogbookTests: XCTestCase {
    func testRecoveryAtomicAppendAndDeletion() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("log.sqlite")
        var book: Logbook? = try Logbook(url: url)
        let t = Date()
        let vehicle = Vehicle(make: "Example", model: "Coupe")
        try book!.save(vehicle)
        var drive = Drive(vehicleID: vehicle.id, vehicleName: vehicle.name, started: t, checkpoint: t)
        var engine = TelemetryEngine()
        let point = try XCTUnwrap(engine.ingest(Fix(time: t, latitude: 0, longitude: 1, horizontalAccuracy: 4), now: t))
        drive.append(point)
        try book!.save(drive, point: point)
        XCTAssertThrowsError(try book!.save(Drive(started: t, checkpoint: t)))
        book = nil
        let reopened = try Logbook(url: url)
        XCTAssertEqual(try reopened.drives(active: true).first, drive)
        XCTAssertEqual(try reopened.points(for: drive.id).count, 1)
        XCTAssertEqual(try reopened.vehicles(), [vehicle])
        drive.state = .finished
        try reopened.save(drive)
        try reopened.deleteVehicle(vehicle.id)
        XCTAssertEqual(try reopened.drives(active: false).first?.vehicleName, vehicle.name)
        try reopened.deleteDrive(drive.id)
        XCTAssertTrue(try reopened.points(for: drive.id).isEmpty)
    }
    func testUpgradeFromFirstSchemaAndRejectNewerSchema() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        let v1 = """
        CREATE TABLE drives(id TEXT PRIMARY KEY, active INTEGER NOT NULL, payload BLOB NOT NULL);
        CREATE UNIQUE INDEX one_session ON drives(active) WHERE active=1;
        CREATE TABLE points(seq INTEGER PRIMARY KEY, drive TEXT NOT NULL REFERENCES drives(id) ON DELETE CASCADE, payload BLOB NOT NULL);
        CREATE INDEX route_order ON points(drive,seq);
        PRAGMA user_version=1;
        """
        XCTAssertEqual(sqlite3_exec(db, v1, nil, nil, nil), SQLITE_OK)
        let time = Date()
        let old = Drive(started: time, checkpoint: time)
        let hex = try JSONEncoder().encode(old).map { String(format: "%02x", $0) }.joined()
        let seed = "INSERT INTO drives VALUES('\(old.id.uuidString)',1,X'\(hex)')"
        XCTAssertEqual(sqlite3_exec(db, seed, nil, nil, nil), SQLITE_OK)
        sqlite3_close(db)
        do {
            let migrated = try Logbook(url: url)
            try migrated.save(Vehicle(model: "Test"))
            XCTAssertEqual(try migrated.drives(active: true), [old])
        }
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(db, "PRAGMA user_version=99", nil, nil, nil), SQLITE_OK)
        sqlite3_close(db)
        XCTAssertThrowsError(try Logbook(url: url))
    }
    func testFailedPointInsertRollsBackSummary() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let book = try Logbook(url: url)
        let time = Date()
        let original = Drive(started: time, checkpoint: time)
        try book.save(original)
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        let trigger = "CREATE TRIGGER reject_sample BEFORE INSERT ON points BEGIN SELECT RAISE(ABORT,'simulated storage error'); END"
        XCTAssertEqual(sqlite3_exec(db, trigger, nil, nil, nil), SQLITE_OK)
        var advance = original
        advance.distance = 150
        var e = TelemetryEngine()
        let p = try XCTUnwrap(e.ingest(Fix(time: time, latitude: 0, longitude: 0, horizontalAccuracy: 2), now: time))
        XCTAssertThrowsError(try book.save(advance, point: p))
        XCTAssertEqual(try book.drives(active: true), [original])
        XCTAssertTrue(try book.points(for: original.id).isEmpty)
    }
}

