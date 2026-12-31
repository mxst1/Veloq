import Foundation
import XCTest
import SQLite3
@testable import VeloqCore

final class GarageTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func drive(for car: Vehicle?, at start: Date? = nil, distance: Double = 1_200,
                       moving: Double = 90) -> Drive {
        let start = start ?? now
        let end = start.addingTimeInterval(100)
        var d = Drive(vehicleID: car?.id, vehicleName: car?.name ?? "", started: start, checkpoint: end)
        d.ended = end; d.state = .finished; d.distance = distance
        d.seconds = 100; d.moving = moving
        return d
    }

    /// A v2 payload independent of the new Codable encoder, exactly the fields
    /// that older installs wrote. Images are synthetic bytes, never user files.
    private func legacyPayload(id: UUID, photo: Data? = nil) throws -> Data {
        var fields: [String: Any] = [
            "id": id.uuidString, "make": "Example", "model": "Coupe", "year": "2022",
            "nickname": "Original", "trim": "Sport", "kind": "Roadster", "engine": "2.0",
            "power": "180", "torque": "200", "drivetrain": "RWD", "transmission": "Manual",
            "fuel": "Petrol", "modifications": "Private modification", "color": "Blue"
        ]
        if let photo { fields["photo"] = photo.base64EncodedString() }
        return try JSONSerialization.data(withJSONObject: fields)
    }

    private func seedLegacy(_ url: URL, id: UUID, photo: Data? = nil) throws {
        // Open once to create the actual existing v2 tables, then seed a legacy
        // encoded record directly, without invoking the new model or saver.
        do { _ = try Logbook(url: url) }
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        var statement: OpaquePointer?
        XCTAssertEqual(sqlite3_prepare_v2(db, "INSERT INTO vehicles VALUES(?,?)", -1, &statement, nil), SQLITE_OK)
        let stmt = try XCTUnwrap(statement)
        defer { sqlite3_finalize(stmt) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        XCTAssertEqual(sqlite3_bind_text(stmt, 1, id.uuidString, -1, transient), SQLITE_OK)
        let data = try legacyPayload(id: id, photo: photo)
        XCTAssertEqual(data.withUnsafeBytes {
            sqlite3_bind_blob(stmt, 2, $0.baseAddress, Int32($0.count), transient)
        }, SQLITE_OK)
        XCTAssertEqual(sqlite3_step(stmt), SQLITE_DONE)
    }

    private func scratch() throws -> (URL, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return (folder, folder.appendingPathComponent("garage.sqlite"))
    }

    func testLegacyV2ProfileRoundTripWithNoMigrationOrDataLoss() throws {
        let (folder, url) = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = UUID()
        let oldPhoto = Data("synthetic image bytes".utf8)
        try seedLegacy(url, id: id, photo: oldPhoto)
        let spec = VehicleSpecification(name: "Tire size", value: "225/45R17")
        let service = MaintenanceEntry(title: "Oil and filter", date: now, odometerMeters: 10_000, notes: "Local garage note")
        do {
            let book = try Logbook(url: url)
            var car = try XCTUnwrap(try book.vehicles().first)
            XCTAssertEqual(car.id, id)
            XCTAssertEqual(car.name, "Original")
            XCTAssertEqual(car.modifications, "Private modification")
            XCTAssertEqual(car.photo, oldPhoto)
            XCTAssertNil(car.odometerMeters)
            XCTAssertTrue(car.privateNotes.isEmpty)
            XCTAssertEqual(car.specifications, [])
            XCTAssertEqual(car.maintenance, [])
            car.odometerMeters = 12_000
            car.privateNotes = "Private note\nSecond line"
            car.specifications = [spec]
            try book.saveVehicleProfile(car)
            try book.saveMaintenance(service, for: car.id)
            // Original drive association remains the same UUID.
            try book.save(drive(for: car))
        }
        let reopened = try Logbook(url: url)
        let saved = try XCTUnwrap(try reopened.vehicles().first)
        XCTAssertEqual(saved.id, id)
        XCTAssertEqual(saved.odometerMeters, 12_000)
        XCTAssertEqual(saved.privateNotes, "Private note\nSecond line")
        XCTAssertEqual(saved.specifications, [spec])
        XCTAssertEqual(saved.maintenance, [service])
        XCTAssertEqual(saved.photo, oldPhoto)
        XCTAssertEqual(try reopened.drives(active: false).first?.vehicleID, id)
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        var statement: OpaquePointer?
        XCTAssertEqual(sqlite3_prepare_v2(db, "PRAGMA user_version", -1, &statement, nil), SQLITE_OK)
        defer { sqlite3_finalize(statement) }
        XCTAssertEqual(sqlite3_step(statement), SQLITE_ROW)
        XCTAssertEqual(sqlite3_column_int(statement, 0), 2)
    }

    func testMaintenanceAtomicEditScopeAndStaleVehicleProfileSave() throws {
        let (folder, url) = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let car = Vehicle(model: "Same name"), other = Vehicle(model: "Same name")
        var stale = car
        let first = MaintenanceEntry(title: "  Oil change  ", date: now, odometerMeters: 500, notes: "Private")
        var newer = MaintenanceEntry(title: "Tires", date: now.addingTimeInterval(3600))
        do {
            let book = try Logbook(url: url)
            try book.save(car); try book.save(other)
            try book.saveMaintenance(first, for: car.id)
            try book.saveMaintenance(newer, for: car.id)
            try book.saveMaintenance(first, for: other.id)
            stale.nickname = "Renamed"
            // Old editor snapshot has no maintenance; profile saves preserve it.
            let merged = try book.saveVehicleProfile(stale)
            XCTAssertEqual(merged.maintenance.map(\.title), ["Tires", "Oil change"])
            newer.notes = "Changed"
            let updated = try book.saveMaintenance(newer, for: car.id)
            XCTAssertEqual(updated.maintenance.first?.notes, "Changed")
            var invalid = newer; invalid.title = ""
            XCTAssertThrowsError(try book.saveMaintenance(invalid, for: car.id))
            XCTAssertThrowsError(try book.saveMaintenance(newer, for: UUID()))
            XCTAssertThrowsError(try book.removeMaintenance(UUID(), for: car.id))
            XCTAssertEqual(try book.vehicles().first { $0.id == car.id }?.maintenance.map(\.title), ["Tires", "Oil change"])
            let removed = try book.removeMaintenance(first.id, for: car.id)
            XCTAssertEqual(removed.maintenance, [newer])
        }
        let reopened = try Logbook(url: url)
        let cars = try reopened.vehicles()
        XCTAssertEqual(cars.first { $0.id == car.id }?.name, "Renamed")
        XCTAssertEqual(cars.first { $0.id == car.id }?.maintenance, [newer])
        XCTAssertEqual(cars.first { $0.id == other.id }?.maintenance.first?.title, "Oil change")
        // Explicit vehicle removal deletes its own details, not another car or
        // any extant drive. Existing archived-drive identity is preserved.
        let recorded = drive(for: car)
        try reopened.save(recorded)
        try reopened.deleteVehicle(car.id)
        XCTAssertEqual(try reopened.vehicles().map(\.id), [other.id])
        XCTAssertEqual(try reopened.drives(active: false), [recorded])
    }

    func testNewPhotoCapDoesNotDestroyLegacyOversizePhoto() throws {
        let (folder, url) = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = UUID()
        let oldPhoto = Data(repeating: 7, count: GarageValidation.maxNewPhotoBytes + 1)
        try seedLegacy(url, id: id, photo: oldPhoto)
        let book = try Logbook(url: url)
        var old = try XCTUnwrap(try book.vehicles().first)
        old.privateNotes = "Keep original photo"
        try book.saveVehicleProfile(old)
        XCTAssertEqual(try book.vehicles().first?.photo, oldPhoto)
        var tooBig = old
        tooBig.photo = Data(repeating: 8, count: GarageValidation.maxNewPhotoBytes + 1)
        XCTAssertThrowsError(try book.saveVehicleProfile(tooBig))
        var new = Vehicle(model: "New")
        new.photo = oldPhoto
        XCTAssertThrowsError(try book.save(new))
        XCTAssertEqual(try book.vehicles().first?.photo, oldPhoto)
        old.photo = nil
        try book.saveVehicleProfile(old)
        XCTAssertNil(try book.vehicles().first?.photo)
    }

    func testFailedMaintenanceWriteRollsBackAndRemainsWritable() throws {
        let (folder, url) = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let book = try Logbook(url: url)
        var car = Vehicle(model: "Existing")
        car.privateNotes = "Original note"
        let old = MaintenanceEntry(title: "Old record", date: now)
        car.maintenance = [old]
        try book.save(car)
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        // Synthetic failure injected only into this test DB's update path.
        XCTAssertEqual(sqlite3_exec(db, "CREATE TRIGGER fail_vehicle BEFORE UPDATE ON vehicles BEGIN SELECT RAISE(ABORT,'simulated garage write error'); END", nil, nil, nil), SQLITE_OK)
        let new = MaintenanceEntry(title: "New service", date: now.addingTimeInterval(10))
        XCTAssertThrowsError(try book.saveMaintenance(new, for: car.id))
        XCTAssertEqual(try book.vehicles(), [car])
        XCTAssertEqual(sqlite3_exec(db, "DROP TRIGGER fail_vehicle", nil, nil, nil), SQLITE_OK)
        let saved = try book.saveMaintenance(new, for: car.id)
        XCTAssertEqual(saved.maintenance, [new, old])
        XCTAssertEqual(saved.privateNotes, car.privateNotes)
    }

    func testProfileAndMaintenanceValidationBounds() {
        var vehicle = Vehicle(model: "Example")
        vehicle.odometerMeters = -1
        XCTAssertNotNil(vehicle.garageValidationMessage)
        vehicle.odometerMeters = .infinity
        XCTAssertNotNil(vehicle.garageValidationMessage)
        vehicle.odometerMeters = GarageValidation.maxOdometerMeters
        XCTAssertNil(vehicle.garageValidationMessage)
        vehicle.privateNotes = String(repeating: "x", count: 2001)
        XCTAssertNotNil(vehicle.garageValidationMessage)
        vehicle.privateNotes = "Multiline\nnotes\tallowed"
        XCTAssertNil(vehicle.garageValidationMessage)
        let duplicate = VehicleSpecification(name: "Test", value: "Value")
        vehicle.specifications = [duplicate, duplicate]
        XCTAssertNotNil(vehicle.garageValidationMessage)
        vehicle.specifications = [VehicleSpecification(name: "Bad\nname", value: "Value")]
        XCTAssertNotNil(vehicle.garageValidationMessage)
        vehicle.specifications = [duplicate]
        let record = MaintenanceEntry(title: "Record", date: now, odometerMeters: 0)
        XCTAssertTrue(record.isValid)
        vehicle.maintenance = [record, record]
        XCTAssertNotNil(vehicle.garageValidationMessage)
        vehicle.maintenance = [record]
        XCTAssertNil(vehicle.garageValidationMessage)
        XCTAssertFalse(MaintenanceEntry(title: String(repeating: "t", count: 81), date: now).isValid)
        XCTAssertFalse(MaintenanceEntry(title: "Bad", date: now, odometerMeters: .nan).isValid)
        XCTAssertFalse(MaintenanceEntry(title: "Bad", date: Date(timeIntervalSince1970: .infinity)).isValid)
    }

    func testVehicleHistoryMileageAndBadgesSeparateFromManualOdometer() throws {
        var car = Vehicle(model: "Same")
        let other = Vehicle(model: "Same")
        car.odometerMeters = 99_000_000
        car.maintenance = [MaintenanceEntry(title: "Service", date: now, odometerMeters: 98_000_000)]
        let first = drive(for: car)
        let second = drive(for: car, at: now.addingTimeInterval(86_400))
        let stationary = drive(for: car, at: now.addingTimeInterval(86_400 * 2), distance: 0, moving: 0)
        var unfinished = drive(for: car); unfinished.state = .paused
        let otherDrive = drive(for: other)
        let unassigned = drive(for: nil)
        var edited = first; edited.title = "Edited"
        let all = [first, second, stationary, unfinished, otherDrive, unassigned, edited]
        let s = VehicleGarageSnapshot(vehicle: car, drives: all)
        let reversed = VehicleGarageSnapshot(vehicle: car, drives: Array(all.reversed()))
        XCTAssertEqual(s.history.count, 3)
        XCTAssertEqual(Set(s.history.map(\.id)), Set([first.id, second.id, stationary.id]))
        XCTAssertEqual(s.history.first?.id, stationary.id)
        XCTAssertEqual(s.totals.tripCount, 2)
        XCTAssertEqual(s.totals.distance, 2_400)
        XCTAssertEqual(s.totals, reversed.totals)
        XCTAssertEqual(s.history, reversed.history)
        XCTAssertEqual(s.achievements, reversed.achievements)
        XCTAssertTrue(try XCTUnwrap(s.achievements.first { $0.id == "garage-service-entry" }).isUnlocked)
        XCTAssertTrue(try XCTUnwrap(s.achievements.first { $0.id == "garage-first-trip" }).isUnlocked)
        XCTAssertEqual(VehicleGarageSnapshot(vehicle: other, drives: all).totals.distance, 1_200)
        // Editing performance fields cannot earn badges. Deleting drives or
        // maintenance records reconciles the retrospective immediately.
        var faster = first; faster.peak = 84; faster.hardestBrake = 11
        XCTAssertEqual(VehicleGarageSnapshot(vehicle: car, drives: [first]).achievements,
                       VehicleGarageSnapshot(vehicle: car, drives: [faster]).achievements)
        car.maintenance = []
        let empty = VehicleGarageSnapshot(vehicle: car, drives: [])
        XCTAssertEqual(empty.totals.distance, 0)
        XCTAssertEqual(empty.unlockedCount, 0)
    }

    func testConflictingDriveAssignmentNeverCountsForEitherCar() {
        let car = Vehicle(model: "First"), other = Vehicle(model: "Second")
        let a = drive(for: car)
        var conflict = a; conflict.vehicleID = other.id
        for v in [car, other] {
            let record = VehicleGarageSnapshot(vehicle: v, drives: [a, conflict])
            XCTAssertEqual(record.totals.tripCount, 0)
            XCTAssertTrue(record.history.isEmpty)
        }
    }

    func testGaragePrivateFieldsNeverAppearInExplicitSocialCardOrDriveRecap() throws {
        var car = Vehicle(make: "Example", model: "Coupe", nickname: "Shareable")
        car.photo = Data("private photo".utf8)
        car.privateNotes = "DO NOT SHARE"
        car.odometerMeters = 987_654_321
        car.specifications = [VehicleSpecification(name: "Secret", value: "Private spec")]
        car.maintenance = [MaintenanceEntry(title: "Private service", date: now, notes: "Private maintenance")]
        let card = SocialGarageVehicle(vehicle: car)
        XCTAssertEqual(card.publishFields, ["label": "Shareable", "make": "Example", "model": "Coupe"])
        let encoded = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(card)) as? [String: Any])
        XCTAssertEqual(Set(encoded.keys), Set(["id", "label", "make", "model"]))
        let d = drive(for: car)
        let local = DriveSharePayload(drive: d, points: [], options: .init())
        XCTAssertNil(local.vehicle)
        let opted = DriveSharePayload(drive: d, points: [], options: .init(vehicle: true))
        XCTAssertEqual(opted.vehicle, "Shareable")
        XCTAssertTrue(opted.route.isEmpty)
    }

    func testPhotoPresentationAndCustomPaintRoundTripWithoutChangingAsset() throws {
        let (folder,url)=try scratch()
        defer {try? FileManager.default.removeItem(at:folder)}
        let id=UUID(), oldPhoto=Data("synthetic legacy bytes".utf8)
        try seedLegacy(url,id:id,photo:oldPhoto)
        do{
            let book=try Logbook(url:url)
            var car=try XCTUnwrap(try book.vehicles().first(where:{$0.id==id}))
            XCTAssertNil(car.photoPresentation)
            XCTAssertFalse(car.fitsPhoto)
            car.photoPresentation="fit"
            car.color="#23C5AF"
            car.kind="Pickup"
            try book.saveVehicleProfile(car)
        }
        let book=try Logbook(url:url)
        var car=try XCTUnwrap(try book.vehicles().first(where:{$0.id==id}))
        XCTAssertEqual(car.id,id)
        XCTAssertTrue(car.fitsPhoto)
        XCTAssertEqual(car.color,"#23C5AF")
        XCTAssertEqual(car.kind,"Pickup")
        XCTAssertEqual(car.photo,oldPhoto)
        car.photoPresentation="unknown-future-value"
        try book.saveVehicleProfile(car)
        car=try XCTUnwrap(try book.vehicles().first(where:{$0.id==id}))
        XCTAssertFalse(car.fitsPhoto)
        XCTAssertEqual(car.photo,oldPhoto)
        car.photoPresentation=nil
        car.photo=nil
        try book.saveVehicleProfile(car)
        let removed=try XCTUnwrap(try book.vehicles().first(where:{$0.id==id}))
        XCTAssertNil(removed.photo)
        XCTAssertNil(removed.photoPresentation)
        XCTAssertEqual(removed.color,"#23C5AF")
        XCTAssertEqual(removed.id,id)
    }

}
