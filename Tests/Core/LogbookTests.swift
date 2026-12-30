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
        XCTAssertEqual(sqlite3_exec(db, "PRAGMA user_version=1", nil, nil, nil), SQLITE_OK)
        sqlite3_close(db)
        do { let migrated = try Logbook(url: url); try migrated.save(Vehicle(model: "Test")) }
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(db, "PRAGMA user_version=99", nil, nil, nil), SQLITE_OK)
        sqlite3_close(db)
        XCTAssertThrowsError(try Logbook(url: url))
    }
}

