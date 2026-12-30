#if VELOQ_CARPLAY && canImport(CarPlay)
import CarPlay
import Combine
import Foundation
import UIKit

/// For the separately provisioned driving-task prototype only. The phone and
/// the head unit must *not* independently open the recorder or recover its session.
@MainActor
enum CarPlayLogbook {
    static let recorder = Recorder()
}

/// Read-only status, no location requests, accounts, performance results, or
/// custom dashboard. Keep this out of the regular iPhone scene manifest.
@MainActor
final class CarPlayLogbookScene: UIResponder, CPTemplateApplicationSceneDelegate {
    private var subscription: AnyCancellable?
    private var template: CPInformationTemplate?

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        let recorder = CarPlayLogbook.recorder
        let initial = Self.items(state: recorder.current?.state, last: recorder.history.first,
                                 units: recorder.prefs.units, available: recorder.storeReady)
        let template = CPInformationTemplate(title: "Veloq logbook", layout: .leading, items: initial, actions: [])
        self.template = template
        // Install synchronously, before returning to CarPlay.
        interfaceController.setRootTemplate(template, animated: false, completion: nil)
        subscription = Publishers.CombineLatest3(
            recorder.$current.map { $0?.state }.removeDuplicates(),
            recorder.$history.map { $0.first }.removeDuplicates(),
            recorder.$prefs.map { $0.units }.removeDuplicates()
        )
        .dropFirst()
        // Ignore position samples and coalesce rapid phone-side edits. This is
        // a glanceable trip summary, not a mirror of the live instruments.
        .throttle(for: .seconds(10), scheduler: RunLoop.main, latest: true)
        .sink { [weak template, weak recorder] snapshot in
            guard let template, let recorder else { return }
            template.items = Self.items(state: snapshot.0, last: snapshot.1, units: snapshot.2, available: recorder.storeReady)
        }
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        subscription?.cancel()
        subscription = nil
        template = nil
    }

    private static func items(state: DriveState?, last: Drive?, units: UnitSystem, available: Bool) -> [CPInformationItem] {
        guard available else {
            return [CPInformationItem(title: "Logbook unavailable", detail: "Check Veloq on iPhone when parked.")]
        }
        if state == .recording { return [CPInformationItem(title: "Trip log", detail: "Recording on iPhone")] }
        if state == .paused { return [CPInformationItem(title: "Trip log", detail: "Paused on iPhone")] }
        guard let last else {
            return [CPInformationItem(title: "No saved trips", detail: "Start your first trip on iPhone while parked.")]
        }
        return [CPInformationItem(title: "Last trip", detail: last.started.formatted(date: .abbreviated, time: .omitted)),
                CPInformationItem(title: "Distance", detail: reading(units.length(last.distance), digits: 1) + " " + units.distanceLabel),
                CPInformationItem(title: "Duration", detail: duration(last.seconds))]
    }
}
#endif
