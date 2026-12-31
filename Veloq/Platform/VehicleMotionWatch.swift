import UIKit
import CoreMotion

/// Foreground only. Core Motion reports classifications, not a GPS stream.
/// One-shot timers run only for a pending 12 s detection or a one-trip expiry,
/// never every second throughout persistent idle monitoring.
@MainActor
final class VehicleMotionWatch: NSObject {
    enum Event { case detected, expired, denied, unavailable }

    private let manager = CMMotionActivityManager()
    private var gate: AutoDriveGate?
    private var callback: ((Event) -> Void)?
    private var holdTimer: Timer?
    private var expiryTimer: Timer?
    private var generation: UUID?
    private var clock: TimeInterval { ProcessInfo.processInfo.systemUptime }

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(backgrounded),
                                               name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(deactivated),
                                               name: UIApplication.willResignActiveNotification, object: nil)
    }
    func start(persistent: Bool = false, requiresDeparture: Bool = false, report: @escaping (Event) -> Void) {
        stop()
        guard CMMotionActivityManager.isActivityAvailable() else { report(.unavailable); return }
        guard UIApplication.shared.applicationState != .background else { report(.expired); return }
        let permission = CMMotionActivityManager.authorizationStatus()
        guard permission != .restricted && permission != .denied else { report(.denied); return }
        callback = report
        let token = UUID()
        generation = token
        gate = AutoDriveGate(at: clock, persistent: persistent, requiresDeparture: requiresDeparture)
        manager.startActivityUpdates(to: .main) { [weak self] activity in
            let qualifies = activity.map {
                $0.confidence == .high && $0.automotive && !$0.stationary && !$0.walking &&
                !$0.running && !$0.cycling && !$0.unknown
            } ?? false
            let departed = activity.map {
                $0.confidence == .high && !$0.automotive && !$0.unknown &&
                ($0.stationary || $0.walking || $0.running || $0.cycling)
            } ?? false
            Task { @MainActor in
                guard let self, self.generation == token else { return }
                let auth = CMMotionActivityManager.authorizationStatus()
                if auth == .denied || auth == .restricted { self.finish(.denied); return }
                guard UIApplication.shared.applicationState == .active else {
                    self.clearPendingMotion(); return
                }
                self.gate?.update(vehicleMoving: qualifies, confirmedNonVehicle: departed, at: self.clock)
                self.scheduleHold(token: token)
            }
        }
        if !persistent {
            expiryTimer = Timer.scheduledTimer(withTimeInterval: AutoDriveGate.timeout, repeats: false) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.generation == token else { return }
                    self.finish(.expired)
                }
            }
        }
    }
    private func scheduleHold(token: UUID) {
        holdTimer?.invalidate(); holdTimer = nil
        guard let since = gate?.movingSince else { return }
        let delay = max(0.05, AutoDriveGate.hold - (clock - since))
        holdTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.tick(token: token) }
        }
    }
    private func tick(token: UUID) {
        guard generation == token, let gate else { return }
        let auth = CMMotionActivityManager.authorizationStatus()
        if auth == .denied || auth == .restricted { finish(.denied); return }
        guard UIApplication.shared.applicationState == .active, auth == .authorized else {
            clearPendingMotion(); return
        }
        switch gate.decision(at: clock, active: true) {
        case .wait: scheduleHold(token: token)
        case .start: finish(.detected)
        case .expire: finish(.expired)
        }
    }
    private func clearPendingMotion() {
        holdTimer?.invalidate(); holdTimer = nil
        gate?.resetWindow()
    }
    @objc private func deactivated() { clearPendingMotion() }
    @objc private func backgrounded() { if generation != nil { finish(.expired) } }
    private func finish(_ event: Event) {
        let deliver = callback
        stop()
        deliver?(event)
    }
    func stop() {
        generation = nil
        gate = nil
        holdTimer?.invalidate(); holdTimer = nil
        expiryTimer?.invalidate(); expiryTimer = nil
        manager.stopActivityUpdates()
        callback = nil
    }
}
