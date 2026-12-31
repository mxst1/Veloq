import SwiftUI

extension MapRouteAccent {
    var color: Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255,
              green: Double((hex >> 8) & 0xFF) / 255,
              blue: Double(hex & 0xFF) / 255)
    }
}

struct MapAppearancePicker: View {
    @Binding var look: MapLook
    var title = "Appearance"
    var identifier = "map-appearance"

    var body: some View {
        Picker(title, selection: $look) {
            Section("Veloq") {
                ForEach(MapLook.allCases.filter { $0.isCustom }, id: \.self) { look in
                    Text(look.label).tag(look)
                }
            }
            Section("Apple Maps") {
                ForEach(MapLook.allCases.filter { !$0.isCustom }, id: \.self) { look in
                    Text(look.label).tag(look)
                }
            }
        }
        .pickerStyle(.menu)
        .accessibilityValue(look.label)
        .accessibilityIdentifier(identifier)
    }
}

/// Part of the recorder's own preferences, including for isolated replay sessions.
struct MapPreferencesControls: View {
    @EnvironmentObject private var app: Recorder

    var body: some View {
        MapAppearancePicker(look: Binding(
            get: { app.prefs.map }, set: { app.prefs.selectMap($0) }
        ))
        Text(app.prefs.map.detail).font(.caption).foregroundStyle(.secondary)

        if app.prefs.map.isCustom {
            Text("OpenFreeMap receives tile requests for the area you view, not your saved route.")
                .font(.caption).foregroundStyle(.secondary)
            Toggle("Use OpenFreeMap", isOn: Binding(
                get: { app.prefs.externalMapTilesAllowed == true },
                set: { app.prefs.externalMapTilesAllowed = $0 }
            ))
            .accessibilityIdentifier("map-provider-consent")
            if !app.prefs.usesExternalMapTiles {
                Text("Apple Maps is used until you turn this on.").font(.caption).foregroundStyle(.secondary)
            }
        }

        Picker("Route accent", selection: $app.prefs.routeAccent) {
            Text("Theme default").tag(nil as MapRouteAccent?)
            ForEach(MapRouteAccent.allCases, id: \.self) { accent in
                Label { Text(accent.label) } icon: {
                    Image(systemName: "circle.fill").foregroundStyle(accent.color)
                }.tag(Optional(accent))
            }
        }
        .pickerStyle(.menu)
        .accessibilityValue(app.prefs.routeAccent?.label ?? "Theme default")
        .accessibilityIdentifier("map-route-accent")

        Toggle("Heading up", isOn: $app.prefs.headingUp)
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
