import AppIntents
import Combine
import Foundation

/// The Shortcuts intent runs in the app process, foregrounded by iOS.
/// A one-shot in-memory request survives a cold SwiftUI root creation.
/// Nothing is persisted or shared with the extension, and none of the intents
/// starts recording, approves a trip, enables motion sensing or shares a pin.
@MainActor
final class ShortcutNavigation: ObservableObject {
    static let shared = ShortcutNavigation()
    @Published var pending: ShortcutDestination?
    private init() {}

    func request(_ destination: ShortcutDestination) {
        pending = destination
    }

    func consume() -> ShortcutDestination? {
        let destination = pending
        pending = nil
        return destination
    }
}

struct OpenDriveIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Drive Console"
    static let description: IntentDescription? = IntentDescription("Open the drive console. Recording must be started separately in Veloq.")
    static let openAppWhenRun = true
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @MainActor func perform() async throws -> some IntentResult {
        ShortcutNavigation.shared.request(.drive)
        return .result()
    }
}

struct OpenGarageIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Garage"
    static let description: IntentDescription? = IntentDescription("Open your private vehicle garage in Veloq.")
    static let openAppWhenRun = true
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @MainActor func perform() async throws -> some IntentResult {
        ShortcutNavigation.shared.request(.garage)
        return .result()
    }
}

struct OpenHistoryIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Drive History"
    static let description: IntentDescription? = IntentDescription("Open your saved drives in Veloq.")
    static let openAppWhenRun = true
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @MainActor func perform() async throws -> some IntentResult {
        ShortcutNavigation.shared.request(.history)
        return .result()
    }
}

struct OpenRecapsIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Drive Recaps"
    static let description: IntentDescription? = IntentDescription("Open your weekly and monthly drive recaps in Veloq.")
    static let openAppWhenRun = true
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @MainActor func perform() async throws -> some IntentResult {
        ShortcutNavigation.shared.request(.recaps)
        return .result()
    }
}

struct VeloqShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenDriveIntent(),
            phrases: ["Open drive console in \(.applicationName)", "Open \(.applicationName) drive console"],
            shortTitle: "Drive console",
            systemImageName: "steeringwheel"
        )
        AppShortcut(
            intent: OpenGarageIntent(),
            phrases: ["Open my garage in \(.applicationName)", "Show \(.applicationName) garage"],
            shortTitle: "Garage",
            systemImageName: "car.side"
        )
        AppShortcut(
            intent: OpenHistoryIntent(),
            phrases: ["Show drive history in \(.applicationName)", "Open \(.applicationName) history"],
            shortTitle: "Drive history",
            systemImageName: "point.topleft.down.to.point.bottomright.curvepath"
        )
        AppShortcut(
            intent: OpenRecapsIntent(),
            phrases: ["Show drive recaps in \(.applicationName)", "Open \(.applicationName) recaps"],
            shortTitle: "Drive recaps",
            systemImageName: "chart.bar"
        )
    }
}
