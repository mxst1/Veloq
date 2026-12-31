import SwiftUI
import CoreLocation
import CoreMotion
import OSLog

@MainActor
final class Recorder: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    @Published private(set) var current: Drive?
    @Published private(set) var history: [Drive] = []
    @Published private(set) var garage: [Vehicle] = []
    @Published private(set) var route: [TrackPoint] = []
    @Published private(set) var indicatedSpeed: Double?
    @Published var prefs: Preferences {
        didSet {
            storePreferences()
            if oldValue.driveLiveActivityEnabled && !prefs.driveLiveActivityEnabled {
                driveActivity?.end()
            } else if prefs.driveLiveActivityEnabled, oldValue.units != prefs.units, let current, current.automaticCandidate != true {
                driveActivity?.observe(drive: current, units: prefs.units, transition: true)
            }
            // Enabling mid-trip does not start an activity. Only begin/resume can.
            if oldValue.autoDriveEnabled != prefs.autoDriveEnabled {
                if prefs.autoDriveEnabled { syncAutomaticDetection() }
                else {
                    cancelAutomaticStart()
                    if current?.automaticCandidate == true, current?.state == .recording { pause() }
                }
            }
            if oldValue.energySavingEnabled != prefs.energySavingEnabled { applySensorPolicy() }
        }
    }
    @Published var message: String?
    @Published var denied = false
    @Published var waiting = false
    @Published private(set) var detectionArmed = false
    @Published private(set) var reducedAccuracy = false
    @Published private(set) var recovered = false
    @Published private(set) var storeReady = false
    private let defaults: UserDefaults
    private var book: Logbook?
    // Never initialize ActivityKit for replay, isolated simulator or other test logbooks.
    private var driveActivity: DriveActivityManager?
    private lazy var location: CLLocationManager = {
        let manager = CLLocationManager()
        manager.delegate = self
        // This is a passive logbook, not turn-by-turn navigation. Avoid the
        // navigation-specific activity policy (including map correction on
        // the tested iOS runtime); we explicitly control when updates stop.
        manager.activityType = .other
        // Measure the best available position rather than asking Core Location
        // for navigation-specific sensor fusion/map correction. A logbook must
        // reflect the actual travelled path, not a snapped navigation route.
        // The acceptance thresholds below are independent of desiredAccuracy.
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
        return manager
    }()
    private let motion = CMMotionManager()
    private var engine = TelemetryEngine()
    private var acceptingSince = Date.distantFuture
    private enum StartIntent { case manual, closedCourse, armVehicleMotion, persistentAutomatic }
    private var pendingStart: StartIntent?
    private lazy var tripWatch = VehicleMotionWatch()
    private var timer: Timer?
    private var stopGate = AutoDriveStopGate()
    private var requiresDeparture = false
    private var background = false
    private var currentPolicy: DriveSensorPolicy?
    private let permitsAutomaticDetection: Bool
    let laboratory: Bool
    #if DEBUG
    private var replayIndex = 0
    private let receiverLog = Logger(subsystem: "app.veloq.logbook", category: "Receiver QA")
    private let logReceiverQuality = ProcessInfo.processInfo.arguments.contains("-ui-receiver-log")
    var recordedReplay: RecordedReplay?
    #endif

    init(folder: URL? = nil, defaults: UserDefaults = .standard, laboratory: Bool = false) {
        self.defaults = defaults
        self.laboratory = laboratory
        permitsAutomaticDetection = folder == nil && !laboratory
        prefs = defaults.data(forKey: "cockpit.v1").flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) } ?? Preferences()
        super.init()
        do {
            var directory = try folder ?? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent("Veloq", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
            let store = try Logbook(url: directory.appendingPathComponent("drives.sqlite"))
            book = store
            history = try store.drives(active: false)
            garage = try store.vehicles()
            #if DEBUG && targetEnvironment(simulator)
            if folder != nil, !laboratory, ProcessInfo.processInfo.arguments.contains("-ui-auto-candidate-fixture"),
               try store.drives(active: true).isEmpty, history.isEmpty {
                let start = Date().addingTimeInterval(-420)
                let draft = Drive(started: start, checkpoint: start.addingTimeInterval(360), state: .paused,
                                  seconds: 360, moving: 300, distance: 2200, automaticCandidate: true)
                try store.save(draft)
            }
            #endif
            if var session = try store.drives(active: true).first {
                session.state = .paused
                try store.save(session)
                route = try store.points(for: session.id)
                current = session
                recovered = true
                if session.automaticCandidate == true { requiresDeparture = true }
            }
            storeReady = true
        } catch { message = error.localizedDescription }
        if folder == nil && !laboratory {
            NotificationCenter.default.addObserver(self, selector: #selector(activated),
                                                   name: UIApplication.didBecomeActiveNotification, object: nil)
            let manager = DriveActivityManager()
            driveActivity = manager
            manager.endOrphansOnLaunch()
        }
        #if DEBUG && targetEnvironment(simulator)
        // A host-driven native receiver check runs outside XCTest. It can only
        // use a fresh, explicitly identified simulator test logbook.
        if let folder, !laboratory,
           ProcessInfo.processInfo.arguments.contains("-ui-isolated"),
           ProcessInfo.processInfo.arguments.contains("-qa-native-receiver"),
           let testID = ProcessInfo.processInfo.environment["VELOQ_TEST_ID"].flatMap(UUID.init(uuidString:)),
           folder.standardizedFileURL == FileManager.default.temporaryDirectory.appendingPathComponent("test." + testID.uuidString).standardizedFileURL {
            Task { @MainActor [weak self] in await self?.runNativeReceiverQA(folder: folder) }
        }
        #endif
    }

    #if DEBUG && targetEnvironment(simulator)
    private func runNativeReceiverQA(folder: URL) async {
        // No alternate receiver, filter, metrics or writes to the normal
        // logbook. Use exactly the same manual-start and save paths as users.
        guard storeReady, current == nil, history.isEmpty else { return }
        prefs.onboarded = true
        prefs.units = .metric
        try? await Task.sleep(for: .seconds(1))
        let permission = location.authorizationStatus
        guard permission == .authorizedAlways || permission == .authorizedWhenInUse else {
            receiverLog.error("Native QA requires an explicitly authorized disposable simulator."); return
        }
        startOrResume()
        guard current?.state == .recording else { return }
        defer { if current != nil { end() } }
        do {
            try Data().write(to: folder.appendingPathComponent("native-ready"), options: .atomic)
            let deadline = Date().addingTimeInterval(60)
            var live = false
            while Date() < deadline && !Task.isCancelled {
                let now = Date()
                if let point = fresh(now), let speed = indicatedSpeed,
                   (70...74).contains(speed * 3.6), route.count >= 4,
                   (current?.distance ?? 0) >= 30, (0...3).contains(now.timeIntervalSince(point.time)) {
                    let stats: [String: Any] = [
                        "speedKPH": speed * 3.6, "freshAgeSeconds": now.timeIntervalSince(point.time),
                        "acceptedSamples": route.count, "distanceMeters": current?.distance ?? 0
                    ]
                    let receipt = try JSONSerialization.data(withJSONObject: stats)
                    try receipt.write(to: folder.appendingPathComponent("native-live.json"), options: .atomic)
                    live = true
                    break
                }
                try await Task.sleep(for: .milliseconds(500))
            }
            if !live { receiverLog.error("Native QA timed out without a fresh 70–74 km/h receiver route."); return }
            // Let the host save an actual cockpit screenshot before finishing.
            let finish = folder.appendingPathComponent("native-finish")
            let finishDeadline = Date().addingTimeInterval(30)
            while !FileManager.default.fileExists(atPath: finish.path) && Date() < finishDeadline && !Task.isCancelled {
                try await Task.sleep(for: .milliseconds(250))
            }
            guard FileManager.default.fileExists(atPath: finish.path) else { return }
            let id = current?.id
            end()
            guard current == nil, history.first?.id == id, history.first?.state == .finished else { return }
            try Data().write(to: folder.appendingPathComponent("native-saved"), options: .atomic)
        } catch { receiverLog.error("Native receiver check failed to complete: \(error.localizedDescription)") }
    }
    #endif

    var vehicle: Vehicle? { garage.first { $0.id == prefs.activeVehicle } }
    func points(_ id: UUID) -> [TrackPoint] {
        do { return try book?.points(for: id) ?? [] }
        catch { message = error.localizedDescription; return [] }
    }
    private func storePreferences() {
        if let data = try? JSONEncoder().encode(prefs) { defaults.set(data, forKey: "cockpit.v1") }
    }
    /// Replace only the committed record, avoiding decoding every other garage
    /// photo on each service/profile edit. Existing vehicle order stays intact.
    private func replaceGarageVehicle(_ vehicle: Vehicle) {
        if let index = garage.firstIndex(where: { $0.id == vehicle.id }) { garage[index] = vehicle }
        else { garage.append(vehicle) }
    }
    @discardableResult
    func saveVehicle(_ vehicle: Vehicle) -> Bool {
        guard let book else { return false }
        do {
            let wasEmpty = garage.isEmpty
            replaceGarageVehicle(try book.saveVehicleProfile(vehicle))
            // First car is convenient to select automatically. In an existing
            // garage, preserve an explicitly chosen "Unassigned" or other car.
            if wasEmpty { prefs.activeVehicle = vehicle.id }
            return true
        } catch { message = error.localizedDescription; return false }
    }
    @discardableResult
    func saveMaintenance(_ entry: MaintenanceEntry, for vehicleID: UUID) -> Bool {
        guard let book else { return false }
        do {
            replaceGarageVehicle(try book.saveMaintenance(entry, for: vehicleID))
            return true
        } catch { message = error.localizedDescription; return false }
    }
    @discardableResult
    func removeMaintenance(_ entryID: UUID, for vehicleID: UUID) -> Bool {
        guard let book else { return false }
        do {
            replaceGarageVehicle(try book.removeMaintenance(entryID, for: vehicleID))
            return true
        } catch { message = error.localizedDescription; return false }
    }
    func removeVehicle(_ id: UUID) {
        do {
            try book?.deleteVehicle(id)
            garage.removeAll { $0.id == id }
            if prefs.activeVehicle == id { prefs.activeVehicle = garage.first?.id }
        } catch { message = error.localizedDescription }
    }
    func edit(_ drive: Drive) {
        do { try book?.save(drive); history = try book?.drives(active: false) ?? [] }
        catch { message = error.localizedDescription }
    }
    func remove(_ drive: Drive) {
        do { try book?.deleteDrive(drive.id); history.removeAll { $0.id == drive.id } }
        catch { message = error.localizedDescription }
    }

    func startOrResume() { request(.manual) }
    func startCourseSession() {
        guard current == nil else { return }
        request(.closedCourse)
    }
    func armAutomaticStart() {
        guard permitsAutomaticDetection, current == nil else { return }
        request(.armVehicleMotion)
    }
    func setAutomaticDetectionEnabled(_ enabled: Bool) {
        prefs.autoDriveEnabled = enabled
        if enabled { syncAutomaticDetection(requestPermission: true) }
    }
    func skipAutomaticTrip() {
        requiresDeparture = true
        cancelAutomaticStart()
        syncAutomaticDetection()
    }
    func cancelAutomaticStart() {
        if pendingStart == .armVehicleMotion || pendingStart == .persistentAutomatic {
            pendingStart = nil; waiting = false
        }
        if detectionArmed { tripWatch.stop(); detectionArmed = false }
    }
    func sceneChanged(_ phase: ScenePhase) {
        background = phase != .active
        if phase == .background {
            cancelAutomaticStart()
            checkpoint()
        }
        if phase == .active { syncAutomaticDetection() }
        applySensorPolicy()
    }
    @objc private func activated() {
        background = false
        syncAutomaticDetection()
        applySensorPolicy()
    }
    private func syncAutomaticDetection(requestPermission: Bool = false) {
        guard permitsAutomaticDetection, prefs.onboarded, prefs.autoDriveEnabled,
              storeReady, current == nil, UIApplication.shared.applicationState == .active else { return }
        let motionAccess = CMMotionActivityManager.authorizationStatus()
        if motionAccess == .denied || motionAccess == .restricted || !CMMotionActivityManager.isActivityAvailable() {
            prefs.autoDriveEnabled = false
            if requestPermission { message = "Motion detection is unavailable. You can still start drives manually." }
            return
        }
        guard !waiting, !detectionArmed else { return }
        switch location.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            startAutomaticWatch(persistent: true)
        case .notDetermined:
            if requestPermission { request(.persistentAutomatic) }
        default:
            // Never repeatedly raise a permission dialog during app launch.
            if requestPermission { denied = true }
        }
    }
    private func request(_ intent: StartIntent) {
        guard storeReady, !waiting, current?.state != .recording else { return }
        cancelAutomaticStart()
        #if DEBUG
        if laboratory { begin(course: intent == .closedCourse); return }
        #endif
        switch location.authorizationStatus {
        case .notDetermined:
            pendingStart = intent
            waiting = true
            location.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: authorized(intent)
        default: denied = true
        }
    }
    private func authorized(_ intent: StartIntent) {
        switch intent {
        case .manual, .closedCourse:
            begin(course: intent == .closedCourse)
        case .armVehicleMotion:
            startAutomaticWatch(persistent: false)
        case .persistentAutomatic:
            syncAutomaticDetection()
        }
    }
    private func startAutomaticWatch(persistent: Bool) {
        guard current == nil, storeReady, (!persistent || prefs.autoDriveEnabled) else { return }
        detectionArmed = true
        tripWatch.start(persistent: persistent, requiresDeparture: persistent && requiresDeparture) { [weak self] event in
            guard let self, self.detectionArmed else { return }
            self.detectionArmed = false
            switch event {
            case .detected:
                guard self.current == nil, self.storeReady, UIApplication.shared.applicationState == .active,
                      !persistent || self.prefs.autoDriveEnabled else { return }
                let permission = self.location.authorizationStatus
                guard permission == .authorizedAlways || permission == .authorizedWhenInUse else {
                    self.denied = true; return
                }
                // Only explicit, one-trip arming may open an ordinary drive.
                // Persistent detection cannot know who is driving.
                if persistent { self.requiresDeparture = true }
                self.begin(detected: persistent)
            case .expired: break
            case .denied:
                if persistent { self.prefs.autoDriveEnabled = false }
                self.message = "Motion access is off. You can still start a drive manually."
            case .unavailable:
                if persistent { self.prefs.autoDriveEnabled = false }
                self.message = "Vehicle motion detection is unavailable on this device. Start your drive manually."
            }
        }
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        reducedAccuracy = manager.accuracyAuthorization == .reducedAccuracy
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            if let intent = pendingStart { pendingStart = nil; waiting = false; authorized(intent) }
            else { syncAutomaticDetection() }
        case .denied, .restricted:
            let wasRequested = pendingStart != nil || detectionArmed || current?.state == .recording
            cancelAutomaticStart()
            pendingStart = nil
            waiting = false
            if current?.state == .recording { pause() }
            if wasRequested { denied = true }
        default: break
        }
    }
    private func begin(course: Bool = false, detected: Bool = false) {
        let now = Date()
        var session = current ?? Drive(vehicleID: detected ? nil : vehicle?.id, vehicleName: detected ? "" : (vehicle?.name ?? ""), started: now, checkpoint: now)
        if current == nil && detected { session.automaticCandidate = true }
        stopGate = AutoDriveStopGate()
        if current == nil && course { session.courseSession = true }
        if current != nil { session.segment += 1 }
        session.state = .recording
        session.checkpoint = now
        session.elevationAnchor = nil
        do { try book?.save(session) } catch { message = error.localizedDescription; return }
        acceptingSince = now
        engine = TelemetryEngine(segment: session.segment)
        indicatedSpeed = nil
        current = session
        recovered = false
        #if DEBUG
        if laboratory {
            if recordedReplay?.finished == true, let points = recordedReplay?.points { recordedReplay = RecordedReplay(points: points) }
            recordedReplay?.resume(at: now)
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.replayStep() }
            }
            return
        }
        #endif
        driveActivity?.begin(drive: session, units: prefs.units,
                             optedIn: prefs.driveLiveActivityEnabled && session.automaticCandidate != true)
        location.allowsBackgroundLocationUpdates = true
        reducedAccuracy = location.accuracyAuthorization == .reducedAccuracy
        location.showsBackgroundLocationIndicator = true
        location.startUpdatingLocation()
        #if DEBUG
        if logReceiverQuality { receiverLog.notice("Started Core Location. Authorization \(self.location.authorizationStatus.rawValue), reduced precision \(self.reducedAccuracy), desired accuracy \(self.location.desiredAccuracy), activity \(self.location.activityType.rawValue).") }
        #endif
        applySensorPolicy()
    }
    private func applySensorPolicy() {
        guard !laboratory, let d = current, d.state == .recording else { return }
        let policy = DriveSensorPolicy(saverEnabled: prefs.energySavingEnabled, background: background,
                                       lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
                                       course: d.courseSession == true)
        guard currentPolicy != policy else { return }
        currentPolicy = policy
        if motion.isDeviceMotionAvailable {
            motion.stopDeviceMotionUpdates()
            motion.deviceMotionUpdateInterval = policy.motionInterval
            motion.startDeviceMotionUpdates()
        }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: policy.checkpointInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let d = self.current, let policy = self.currentPolicy else { return }
                if d.automaticCandidate == true, AutoDriveStopGate.needsReviewWithoutSignal(
                    now: Date(), acceptedSince: self.acceptingSince, latest: self.route.last?.time) {
                    self.pause()
                    return
                }
                // Each accepted GPS sample has already committed its summary.
                // Avoid another SQLite write for a freshly saved checkpoint.
                if Date().timeIntervalSince(d.checkpoint) >= policy.checkpointInterval - 0.25 {
                    self.checkpoint()
                }
                self.applySensorPolicy()
            }
        }
    }
    func checkpoint() {
        guard var d = current, d.state == .recording else { return }
        d.tick(Date())
        do {
            try book?.save(d)
            current = d
            if prefs.driveLiveActivityEnabled && d.automaticCandidate != true {
                driveActivity?.observe(drive: d, units: prefs.units)
            }
        } catch { failRecording(error) }
    }
    func pause() {
        guard var d = current, d.state == .recording else { return }
        d.tick(Date())
        d.state = .paused
        stopSensors()
        current = d
        do {
            try book?.save(d)
            driveActivity?.end(drive: d, units: prefs.units)
        } catch {
            driveActivity?.end()
            message = error.localizedDescription
        }
    }
    func end() {
        // Generic manual end cannot approve or save a detected passenger trip.
        if current?.automaticCandidate == true { pause(); return }
        guard var d = current else { return }
        let now = Date()
        d.tick(now)
        d.ended = now
        d.state = .finished
        do {
            try book?.save(d)
            driveActivity?.end(drive: d, units: prefs.units)
            stopSensors()
            current = nil
            route = []
            recovered = false
            history.insert(d, at: 0)
            requiresDeparture = true
            syncAutomaticDetection()
        } catch { failRecording(error) }
    }
    func confirmAutomaticDrive(vehicleID: UUID?) {
        guard var d = current, d.automaticCandidate == true, d.state == .paused, let book else { return }
        // Classify as a driver trip only when reviewed and confirmed while parked.
        let selected = garage.first { $0.id == vehicleID }
        d.vehicleID = selected?.id
        d.vehicleName = selected?.name ?? ""
        d.automaticCandidate = nil
        d.ended = d.checkpoint
        d.state = .finished
        do {
            try book.save(d)
            clearAutomaticCandidate()
            history.insert(d, at: 0)
            syncAutomaticDetection()
        } catch {
            message = "The detected trip is still waiting for review. " + error.localizedDescription
        }
    }
    func discardAutomaticDrive() {
        guard let d = current, d.automaticCandidate == true, d.state == .paused, let book else { return }
        do {
            try book.deleteDrive(d.id)
            clearAutomaticCandidate()
            syncAutomaticDetection()
        } catch { message = "Could not discard the detected trip. " + error.localizedDescription }
    }
    private func clearAutomaticCandidate() {
        stopSensors()
        current = nil
        route = []
        recovered = false
        requiresDeparture = true
    }
    private func stopSensors() {
        timer?.invalidate()
        timer = nil
        currentPolicy = nil
        stopGate = AutoDriveStopGate()
        if !laboratory {
            location.stopUpdatingLocation()
            location.allowsBackgroundLocationUpdates = false
            motion.stopDeviceMotionUpdates()
        }
        indicatedSpeed = nil
    }
    private func failRecording(_ error: Error) {
        driveActivity?.end()
        stopSensors()
        current?.state = .paused
        message = "Recording paused. " + error.localizedDescription
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        #if DEBUG
        if logReceiverQuality { receiverLog.notice("Location error code \((error as NSError).code)") }
        #endif
        if (error as? CLError)?.code == .locationUnknown { return }
        if (error as? CLError)?.code == .denied { pause(); denied = true; return }
        message = error.localizedDescription
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let now = Date()
        var check: MotionCheck?
        if let m = motion.deviceMotion {
            let a = m.userAcceleration, r = m.rotationRate
            check = MotionCheck(time: now.addingTimeInterval(m.timestamp - ProcessInfo.processInfo.systemUptime),
                                accelerationG: hypot(hypot(a.x, a.y), a.z), rotationRate: hypot(hypot(r.x, r.y), r.z))
        }
        for l in locations {
            #if DEBUG
            if logReceiverQuality { receiverLog.notice("Receiver fix age \(now.timeIntervalSince(l.timestamp)) s, accuracy \(l.horizontalAccuracy) m, speed \(l.speed) m/s, seconds after start \(l.timestamp.timeIntervalSince(self.acceptingSince)).") }
            #endif
            accept(Fix(time: l.timestamp, latitude: l.coordinate.latitude, longitude: l.coordinate.longitude,
                       horizontalAccuracy: l.horizontalAccuracy, speed: l.speed, speedAccuracy: l.speedAccuracy,
                       altitude: l.altitude, verticalAccuracy: l.verticalAccuracy, course: l.course, courseAccuracy: l.courseAccuracy),
                   now: now, motion: check)
        }
    }
    private func accept(_ fix: Fix, now: Date, motion: MotionCheck? = nil) {
        guard var d = current, d.state == .recording, fix.time >= acceptingSince,
              let p = engine.ingest(fix, now: now, motion: motion) else { return }
        d.append(p)
        do {
            try book?.save(d, point: p)
            route.append(p)
            current = d
            indicatedSpeed = engine.displaySpeed
            if prefs.driveLiveActivityEnabled && d.automaticCandidate != true {
                driveActivity?.observe(drive: d, units: prefs.units)
            }
            // Keep a candidate pending, never automatically save or count it.
            if d.automaticCandidate == true, stopGate.observe(p, now: now) { pause() }
        } catch { failRecording(error) }
    }
    func fresh(_ date: Date) -> TrackPoint? {
        guard current?.state == .recording, let p = route.last, p.time >= acceptingSince,
              date.timeIntervalSince(p.time) <= TelemetryEngine.signalTimeout else { return nil }
        return p
    }
    #if DEBUG
    private func replayStep() {
        if recordedReplay != nil {
            let now = Date()
            while let fix = recordedReplay?.next(at: now) { accept(fix, now: now) }
            if recordedReplay?.finished == true { end() }
            return
        }
        replayIndex += 1
        let phase = replayIndex % 60
        let now = Date()
        if (30..<40).contains(phase) { checkpoint(); return }
        let travel = Double(replayIndex / 60 * 50 + max(0, phase - 10))
        let fix = Fix(time: now, latitude: 37.32, longitude: -122.03 + travel * 0.00014,
                      horizontalAccuracy: phase == 25 ? 100 : 3, speed: phase <= 10 ? 0 : 12.4,
                      speedAccuracy: 0.3, altitude: 20 + travel * 0.2, verticalAccuracy: 2, course: 90, courseAccuracy: 3)
        accept(fix, now: now)
    }
    #endif
}

#if DEBUG && targetEnvironment(simulator)
/// Independent diagnostic only. No Recorder session, map, motion, route persistence or
/// background session is used. A probe can never satisfy the native QA gate.
@MainActor
private final class NativeProbeStats {
    let began = Date()
    var updateEvents = 0
    var nullLocations = 0
    var errors: [String] = []
    var diagnosticFlags = Set<String>()
    private var previous: CLLocation?
    private(set) var freshCount = 0
    private(set) var movingMeters: Double = 0
    private(set) var movingSamplesNear20MPS = 0
    private var samples: [[String: Any]] = []

    func add(_ location: CLLocation) {
        let age = Date().timeIntervalSince(location.timestamp)
        let elapsed = location.timestamp.timeIntervalSince(began)
        let valid = elapsed >= 0 && (0...3).contains(age) && (0...35).contains(location.horizontalAccuracy)
        let unique = previous.map { $0.timestamp < location.timestamp } ?? true
        var entry: [String: Any] = ["secondsAfterProbeStart": elapsed, "ageSeconds": age,
                                    "freshAccurate": valid && unique]
        if location.horizontalAccuracy.isFinite { entry["horizontalAccuracy"] = location.horizontalAccuracy }
        if location.speed.isFinite { entry["receiverSpeedMPS"] = location.speed }
        if valid && unique {
            freshCount += 1
            if let previous {
                let dt = location.timestamp.timeIntervalSince(previous.timestamp)
                let travel = location.distance(from: previous)
                if travel.isFinite && dt > 0 {
                    movingMeters += travel
                    let measured = travel / dt
                    entry["displacementSpeedMPS"] = measured
                    if (70...74).contains(measured * 3.6) { movingSamplesNear20MPS += 1 }
                }
            }
            previous = location
        }
        samples.append(entry)
    }
    func report(api: String) -> [String: Any] {
        ["api": api, "updateEvents": updateEvents, "nullLocations": nullLocations,
         "freshAccurateDistinctLocations": freshCount, "measuredTravelMeters": movingMeters,
         "movingSamplesNear20MPS": movingSamplesNear20MPS, "errors": errors,
         "diagnosticFlags": diagnosticFlags.sorted(), "samples": samples]
    }
}

@MainActor
private final class NativeForegroundManagerProbe: NSObject, @preconcurrency CLLocationManagerDelegate {
    let stats = NativeProbeStats()
    let manager = CLLocationManager()
    override init() {
        super.init()
        manager.delegate = self
        manager.activityType = .other
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        stats.updateEvents += 1
        for location in locations { stats.add(location) }
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        stats.errors.append("Core Location error \((error as NSError).code)")
    }
    func stop() {
        manager.stopUpdatingLocation()
        manager.delegate = nil
    }
}

@MainActor
struct NativeLocationProbeView: View {
    let folder: URL
    var body: some View {
        Text("Isolated native sensor diagnostics")
            .task { await investigate() }
    }
    private func investigate() async {
        // Run on a fresh foreground process without MapKit. The host grants
        // permission only to its disposable simulator and supplies the route.
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        catch { return }
        let legacy = NativeForegroundManagerProbe()
        let auth = legacy.manager.authorizationStatus
        guard auth == .authorizedAlways || auth == .authorizedWhenInUse else { return }
        legacy.manager.startUpdatingLocation()
        try? await Task.sleep(for: .seconds(10))
        legacy.stop()
        let legacyReport = legacy.stats.report(api: "foreground CLLocationManager")
        try? await Task.sleep(for: .seconds(1))

        let modern = NativeProbeStats()
        let stream = Task { @MainActor in
            do {
                for try await update in CLLocationUpdate.liveUpdates(.default) {
                    guard !Task.isCancelled else { break }
                    modern.updateEvents += 1
                    if let location = update.location { modern.add(location) }
                    else { modern.nullLocations += 1 }
                    if #available(iOS 18.0, *) {
                        if update.authorizationDenied { modern.diagnosticFlags.insert("authorizationDenied") }
                        if update.authorizationDeniedGlobally { modern.diagnosticFlags.insert("authorizationDeniedGlobally") }
                        if update.authorizationRestricted { modern.diagnosticFlags.insert("authorizationRestricted") }
                        if update.insufficientlyInUse { modern.diagnosticFlags.insert("insufficientlyInUse") }
                        if update.locationUnavailable { modern.diagnosticFlags.insert("locationUnavailable") }
                        if update.accuracyLimited { modern.diagnosticFlags.insert("accuracyLimited") }
                        if update.serviceSessionRequired { modern.diagnosticFlags.insert("serviceSessionRequired") }
                    }
                }
            } catch {
                if !Task.isCancelled { modern.errors.append(error.localizedDescription) }
            }
        }
        try? await Task.sleep(for: .seconds(10))
        stream.cancel()
        let report: [String: Any] = ["diagnosticOnly": true, "authorization": auth.rawValue,
                                     "legacy": legacyReport,
                                     "modern": modern.report(api: "foreground CLLocationUpdate.liveUpdates")]
        do {
            let data = try JSONSerialization.data(withJSONObject: report)
            try data.write(to: folder.appendingPathComponent("native-probe.json"), options: .atomic)
        } catch { Logger(subsystem: "app.veloq.logbook", category: "Receiver QA").error("Independent receiver probe could not save its diagnostic result: \(error.localizedDescription)") }
    }
}
#endif

