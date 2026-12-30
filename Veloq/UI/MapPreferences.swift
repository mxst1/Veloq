import SwiftUI

enum MapFollowDistance: String, CaseIterable, Codable {
    case close, normal, wide

    var label: String {
        switch self { case .close: return "Close"; case .normal: return "Standard"; case .wide: return "Wide" }
    }

    /// Camera-to-subject distance, in meters. Not a map scale.
    var meters: Double {
        switch self { case .close: return 470; case .normal: return 850; case .wide: return 1_650 }
    }
}

/// Part of the recorder's own preferences, including for isolated replay sessions.
struct MapPreferencesControls: View {
    @EnvironmentObject private var app: Recorder

    var body: some View {
        Picker("Following view", selection: Binding(
            get: { app.prefs.mapDistance ?? .normal },
            set: { app.prefs.mapDistance = $0 }
        )) {
            ForEach(MapFollowDistance.allCases, id: \.self) { Text($0.label).tag($0) }
        }
        .pickerStyle(.menu)
        .accessibilityValue((app.prefs.mapDistance ?? .normal).label)
        .accessibilityIdentifier("map-follow-distance")
        Toggle("Bold route line", isOn: Binding(get: { app.prefs.boldRoute ?? false }, set: { app.prefs.boldRoute = $0 }))
            .accessibilityIdentifier("map-bold-route")
    }
}
