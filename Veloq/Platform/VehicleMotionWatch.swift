import UIKit
import CoreMotion

/// Foreground only: request motion, not a stream of pre-trip locations.
@MainActor
final class VehicleMotionWatch: NSObject {
    enum Event { case detected, expired, denied, unavailable }

    private let manager = CMMotionActivityManager()
    private var gate: AutoDriveGate?
    private var callback: ((Event) -> Void)?
    private var timer: Timer?
    private var generation: UUID?
    private var clock: TimeInterval { ProcessInfo.processInfo.systemUptime }

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(backgrounded),
                                               name: UIApplication.didEnterBackgroundNotification, object: nil)
    }
    func start(report: @escaping (Event) -> Void) {
        stop()
        guard CMMotionActivityManager.isActivityAvailable() else { report(.unavailable); return }
        guard UIApplication.shared.applicationState != .background else { report(.expired); return }
        let permission = CMMotionActivityManager.authorizationStatus()
        guard permission != .restricted && permission != .denied else { report(.denied); return }
        callback = report
        let token = UUID()
        generation = token
        gate = AutoDriveGate(at: clock)
        manager.startActivityUpdates(to: .main) { [weak self] activity in
            // Callbacks report classification *changes*, not periodic confirmation.
            let qualifies = activity.map {
                $0.confidence == .high && $0.automotive && !$0.stationary && !$0.walking &&
                !$0.running && !$0.cycling && !$0.unknown
            } ?? false
            Task { @MainActor in
                guard let self, self.generation == token else { return }
                let now = self.clock
                self.gate?.update(vehicleMoving: qualifies, at: now)
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick(token: token) }
        }
    }
    private func tick(token: UUID) {
        guard generation == token, let gate else { return }
        let auth = CMMotionActivityManager.authorizationStatus()
        if auth == .denied || auth == .restricted { finish(.denied); return }
        // .inactive may be the motion-permission alert. Never start in that state.
        if clock - gate.armedAt >= AutoDriveGate.timeout { finish(.expired); return }
        guard UIApplication.shared.applicationState == .active, auth == .authorized else { return }
        switch gate.decision(at: clock, active: true) {
        case .wait: return
        case .start: finish(.detected)
        case .expire: finish(.expired)
        }
    }
    @objc private func backgrounded() { if generation != nil { finish(.expired) } }
    private func finish(_ event: Event) {
        let deliver = callback
        stop()
        deliver?(event)
    }
    func stop() {
        generation = nil
        gate = nil
        timer?.invalidate()
        timer = nil
        manager.stopActivityUpdates()
        callback = nil
    }
}
