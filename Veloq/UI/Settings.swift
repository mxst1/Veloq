import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var app: Recorder
    @Environment(\.dismiss) var dismiss
    @State private var reset = false
    #if DEBUG
    @State private var lab: Recorder?
    #endif
    var body: some View {
        NavigationStack {
            Form {
                Section("Instruments") {
                    choice("Theme", $app.prefs.theme)
                    choice("Accent", $app.prefs.tint)
                    choice("Speedometer", $app.prefs.dial)
                    Picker("Units", selection: $app.prefs.units) {
                        Text("Metric").tag(UnitSystem.metric); Text("Imperial").tag(UnitSystem.imperial)
                    }
                    Menu("Apply dashboard preset") {
                        Button("Touring") { app.prefs.dial = .arc; app.prefs.widgets = [.distance,.elapsed,.mean,.altitude] }
                        Button("Minimal") { app.prefs.dial = .digital; app.prefs.widgets = [.distance,.elapsed] }
                        Button("Telemetry") { app.prefs.dial = .rail; app.prefs.widgets = [.acceleration,.brake,.lateral,.heading] }
                    }
                    NavigationLink("Telemetry widgets") { WidgetEditor() }
                }
                Section {
                    MapPreferencesControls()
                } header: {
                    Text("Map")
                } footer: {
                    Text("Choose an Apple appearance to use Apple Maps instead. Route accent changes the live track; history keeps its measurement colors.")
                }
                if !app.laboratory {
                    Section {
                        Toggle("Drive status in CarPlay", isOn: $app.prefs.driveLiveActivityEnabled)
                            .accessibilityIdentifier("drive-live-activity-toggle")
                    } header: {
                        Text("Live Activity")
                    } footer: {
                        Text("Off by default. On your next ordinary drive, show recorded distance, elapsed time and recording status on supported iOS 26 CarPlay dashboards and the iPhone Lock Screen or Dynamic Island. Others nearby may see those totals. No route, location, speed or vehicle name is shown. Pause, finish or turn this off to remove the card. iOS controls availability.")
                    }
                }
                if !app.laboratory {
                    Section("Recording") {
                        NavigationLink("Automatic drives") { AutomaticDriveSettings() }
                            .accessibilityIdentifier("automatic-driving-settings")
                    }
                }
                Section("Feedback") {
                    Toggle("Selection haptics", isOn: $app.prefs.haptics)
                    Toggle("Interface animations", isOn: $app.prefs.animations)
                }
                Section { Button("Reset dashboard settings", role: .destructive) { reset = true } }
                #if DEBUG
                if !app.laboratory {
                    Section("Development") {
                        Button("Open isolated replay lab") {
                            openLab()
                        }
                        if !app.history.isEmpty {
                            Menu("Replay a saved route") {
                                ForEach(app.history) { drive in
                                    Button(drive.name) { openLab(drive: drive) }
                                }
                            }
                        }
                    }
                }
                #endif
            }.navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() } }
        }.confirmationDialog("Restore the original dashboard settings?", isPresented: $reset) {
            Button("Reset settings", role: .destructive) {
                var prefs = Preferences()
                prefs.onboarded = true; prefs.activeVehicle = app.prefs.activeVehicle
                app.prefs = prefs
            }
        }
        #if DEBUG
        .fullScreenCover(isPresented: Binding(get: { lab != nil }, set: { if !$0 { lab?.pause(); lab = nil } })) {
            if let lab {
                VStack(spacing: 0) {
                    HStack { Spacer(); Button("Close lab") { lab.pause(); self.lab = nil } }.padding(.horizontal)
                    Root().environmentObject(lab)
                }
            }
        }
        #endif
    }
    #if DEBUG
    private func openLab(drive: Drive? = nil) {
        let key = "lab." + UUID().uuidString
        let sandbox = Recorder(folder: FileManager.default.temporaryDirectory.appendingPathComponent(key), defaults: UserDefaults(suiteName: key)!, laboratory: true)
        sandbox.prefs.onboarded = true
        if let drive {
            let points = app.points(drive.id)
            guard !points.isEmpty else { app.message = "This drive has no GPS samples to replay."; return }
            sandbox.recordedReplay = RecordedReplay(points: points)
        }
        lab = sandbox
    }
    #endif
    func choice<T>(_ title: String, _ value: Binding<T>) -> some View where T: RawRepresentable & CaseIterable & Hashable, T.RawValue == String {
        Picker(title, selection: value) { ForEach(Array(T.allCases), id: \.self) { Text($0.rawValue).tag($0) } }
            .pickerStyle(.menu).accessibilityIdentifier(title)
    }
}
struct WidgetEditor: View {
    @EnvironmentObject var app: Recorder
    var body: some View {
        List {
            Section("Visible · drag to reorder") {
                ForEach(app.prefs.widgets, id: \.self) { item in
                    Button { app.prefs.widgets.removeAll { $0 == item } } label: { Label(item.rawValue, systemImage: "minus.circle") }
                }.onMove { app.prefs.widgets.move(fromOffsets: $0, toOffset: $1) }
            }
            Section("Available") {
                ForEach(Instrument.allCases.filter { !app.prefs.widgets.contains($0) }, id: \.self) { item in
                    Button { app.prefs.widgets.append(item) } label: { Label(item.rawValue, systemImage: "plus.circle") }
                }
            }
        }.environment(\.editMode, .constant(.active)).navigationTitle("Widgets")
    }
}

