import SwiftUI

@main
struct VeloqApp: App {
    @StateObject private var recorder: Recorder
    init() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ui-isolated") {
            let testID = ProcessInfo.processInfo.environment["VELOQ_TEST_ID"].flatMap(UUID.init(uuidString:)) ?? UUID()
            let suite = "test." + testID.uuidString
            _recorder = StateObject(wrappedValue: Recorder(folder: FileManager.default.temporaryDirectory.appendingPathComponent(suite), defaults: UserDefaults(suiteName: suite)!, laboratory: ProcessInfo.processInfo.arguments.contains("-ui-replay")))
            return
        }
        #endif
        #if VELOQ_CARPLAY
        _recorder = StateObject(wrappedValue: CarPlayLogbook.recorder)
        #else
        _recorder = StateObject(wrappedValue: Recorder())
        #endif
    }
    var body: some Scene {
        WindowGroup {
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("-ui-isolated"),
               ProcessInfo.processInfo.arguments.contains("-qa-location-probe"),
               !ProcessInfo.processInfo.arguments.contains("-qa-native-receiver"),
               let testID = ProcessInfo.processInfo.environment["VELOQ_TEST_ID"].flatMap(UUID.init(uuidString:)) {
                NativeLocationProbeView(folder: FileManager.default.temporaryDirectory.appendingPathComponent("test." + testID.uuidString))
            } else {
                Root().environmentObject(recorder)
            }
            #else
            Root().environmentObject(recorder)
            #endif
        }
    }
}

enum SectionTab: Hashable { case home, drive, history, garage, social }

struct Root: View {
    @EnvironmentObject var app: Recorder
    @Environment(\.colorScheme) var scheme
    @Environment(\.scenePhase) var phase
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.openURL) var openURL
    @State private var tab = SectionTab.home
    @StateObject private var social = SocialStore()
    var body: some View {
        let prefs = app.prefs
        let p = Palette(theme: prefs.theme, tint: prefs.tint, light: prefs.theme == .pure && scheme == .light)
        VStack(spacing: 0) {
            #if DEBUG
            if app.laboratory {
                Caption("Replay lab · temporary records").foregroundStyle(.black).frame(maxWidth: .infinity).padding(5).background(Color.orange)
            }
            #endif
            TabView(selection: $tab) {
                NavigationStack { HomeView(tab: $tab) }.tabItem { Label("Home", systemImage: "gauge.with.dots.needle.50percent") }.tag(SectionTab.home)
                NavigationStack { Cockpit() }.tabItem { Label("Drive", systemImage: "steeringwheel") }.tag(SectionTab.drive)
                NavigationStack { HistoryView() }.tabItem { Label("History", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }.tag(SectionTab.history)
                NavigationStack { GarageView() }.tabItem { Label("Garage", systemImage: "car.2") }.tag(SectionTab.garage)
                NavigationStack { SocialHub() }.tabItem { Label("Social", systemImage: "person.2") }.tag(SectionTab.social)
            }
        }.environment(\.palette, p).environmentObject(social).modifier(SocialSessionBridge(recorder: app, social: social)).foregroundStyle(p.ink).tint(p.light ? p.ink : p.accent)
            .preferredColorScheme(prefs.theme == .pure ? nil : .dark)
            .sensoryFeedback(.selection, trigger: tab) { _,_ in prefs.haptics }
            .transaction { if reduceMotion || !prefs.animations { $0.animation = nil } }
            .onAppear { if app.current != nil { tab = .drive } }
            .onChange(of: app.current?.id) { old, new in if old == nil && new != nil { tab = .drive } }
            .onOpenURL { url in if let code = SocialInvite.code(from: url) { tab = .social; social.receiveInvite(code) } }
            .onChange(of: phase) { _, new in if new == .background { app.checkpoint() } }
            .fullScreenCover(isPresented: Binding(get: { !app.prefs.onboarded }, set: { _ in })) { Welcome().environment(\.palette, p) }
            .alert("Location access needed", isPresented: $app.denied) {
                Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Allow precise location while using Veloq to record speed and a route. You can still browse your garage and history.") }
            .alert("Drive log", isPresented: Binding(get: { app.message != nil }, set: { if !$0 { app.message = nil } })) {
                Button("OK") { app.message = nil }
            } message: { Text(app.message ?? "") }
    }
}

struct Welcome: View {
    @EnvironmentObject var app: Recorder
    @Environment(\.palette) var p
    @State private var firstVehicle = ""
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Brand().padding(.top, 12)
                Spacer(minLength: 10)
                Text("Your drive,\nin detail.").font(.system(size: 46, weight: .heavy)).tracking(-2).accessibilityAddTraits(.isHeader)
                Text("Record your route and instruments on this iPhone. Veloq asks for precise location when you start a drive and keeps recording with the screen locked.")
                    .font(.body).foregroundStyle(p.muted)
                VStack(alignment: .leading, spacing: 10) {
                    Caption("Instruments")
                    Picker("Measurement units", selection: $app.prefs.units) {
                        Text("Metric").tag(UnitSystem.metric); Text("Imperial").tag(UnitSystem.imperial)
                    }.pickerStyle(.segmented)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Caption("Appearance")
                    Picker("Theme", selection: $app.prefs.theme) { ForEach(Theme.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Caption("Map appearance")
                    MapAppearancePicker(look: $app.prefs.map, title: "Map", identifier: "welcome-map-appearance")
                }
                VStack(alignment: .leading, spacing: 10) {
                    Caption("First vehicle · optional")
                    TextField("Vehicle nickname", text: $firstVehicle).textFieldStyle(.roundedBorder)
                }
            }.padding(24)
        }.safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 9) {
                if app.prefs.map.isCustom {
                    Text("\(app.prefs.map.label) uses OpenFreeMap. Continue to allow tile requests for the area you view. Saved routes aren't uploaded.")
                        .font(.footnote).foregroundStyle(p.muted)
                    Button("Use Apple Maps instead") { app.prefs.selectMap(.standard) }
                        .font(.footnote.weight(.semibold))
                } else {
                    Text("You chose Apple Maps. You can change your map in Settings.")
                        .font(.footnote).foregroundStyle(p.muted)
                }
                PrimaryAction(title: "Open dashboard", icon: "steeringwheel") {
                    if let name = firstVehicle.trimmingCharacters(in: .whitespacesAndNewlines).nonempty {
                        guard app.saveVehicle(Vehicle(nickname: name)) else { return }
                    }
                    // Continuing through the visible provider disclosure is the
                    // initial opt-in. A preselected style alone isn't consent.
                    app.prefs.externalMapTilesAllowed = app.prefs.map.isCustom
                    app.prefs.onboarded = true
                }
            }.padding(.horizontal, 24).padding(.vertical, 10).background(p.paper)
        }.frame(maxWidth: .infinity).background(p.paper).foregroundStyle(p.ink)
    }
}

struct HomeView: View {
    @EnvironmentObject var app: Recorder
    @Environment(\.palette) var p
    @Binding var tab: SectionTab
    @State private var settings = false
    var body: some View {
        let stats = DriverStats(drives: app.history), u = app.prefs.units
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack { Brand(); Spacer(); Button { settings = true } label: { Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44) }.accessibilityLabel("Settings") }
                VStack(alignment: .leading, spacing: 8) {
                    HStack { Caption("Driver log"); Spacer(); Image(systemName: "circle.inset.filled").font(.caption2); Text("LOCAL").font(.caption2.monospaced().bold()) }.foregroundStyle(p.muted)
                    Text(app.vehicle?.name ?? "Open drive").font(.largeTitle.bold()).tracking(-1.5)
                    Rectangle().fill(p.line).frame(height: 1)
                    SpeedDial(speed: app.history.first?.peak, units: u, style: app.prefs.dial,
                              label: app.history.isEmpty ? "Awaiting first drive" : "Last drive · peak speed")
                    PrimaryAction(title: app.current == nil ? "Start drive" : "Return to drive", icon: "steeringwheel") {
                        tab = .drive
                        if app.current == nil { app.startOrResume() }
                    }.disabled(!app.storeReady)
                }.padding(16).background(p.panel, in: RoundedRectangle(cornerRadius: 12))
                HStack {
                    DataCell(label: "Total distance", value: reading(u.length(stats.distance), digits: 1), unit: u.distanceLabel)
                    DataCell(label: "Drive time", value: duration(stats.seconds))
                    DataCell(label: "Drives", value: String(stats.drives.count))
                }
                Divider()
                HStack { Text("Last outing").font(.headline); Spacer(); if !app.history.isEmpty { Button("History") { tab = .history } } }
                if let last = app.history.first {
                    NavigationLink { DriveDetail(id: last.id) } label: { DriveRow(drive: last) }.buttonStyle(.plain)
                } else {
                    Label("Your first saved route will appear here.", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                        .font(.subheadline).foregroundStyle(p.muted)
                }
                Divider()
                NavigationLink { PersonalStats() } label: {
                    HStack {
                        Image(systemName: "flag.checkered").foregroundStyle(p.accent)
                        VStack(alignment: .leading) { Text("Driver record").font(.headline); Text("Level " + String(stats.level) + " · " + String(stats.xp) + " XP").font(.caption).foregroundStyle(p.muted) }
                        Spacer(); Image(systemName: "chevron.right")
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("driver-record")
            }.padding(.horizontal, 18).padding(.bottom, 24)
        }.background(p.paper).toolbar(.hidden, for: .navigationBar).sheet(isPresented: $settings) { SettingsView() }
    }
}

struct PersonalStats: View {
    @EnvironmentObject var app: Recorder
    var body: some View {
        let s = DriverStats(drives: app.history), u = app.prefs.units
        let month = app.history.filter { Calendar.current.isDate($0.started, equalTo: Date(), toGranularity: .month) }
        List {
            Section("Lifetime") {
                LabeledContent("Total distance", value: reading(u.length(s.distance), digits: 1) + " " + u.distanceLabel)
                LabeledContent("Average outing", value: reading(u.length(s.averageDistance), digits: 1) + " " + u.distanceLabel)
                LabeledContent("Drive time", value: duration(s.seconds))
                LabeledContent("Ascent", value: reading(u.height(s.climb)) + " " + u.heightLabel)
            }
            Section(Date().formatted(.dateTime.month(.wide).year())) {
                LabeledContent("Drives", value: String(month.count))
                LabeledContent("Distance", value: reading(u.length(DriverStats(drives: month).distance), digits: 1) + " " + u.distanceLabel)
            }
            Section("Level " + String(s.level)) {
                ProgressView(value: Double(s.xp % 100), total: 100)
                Text("25 XP for the first recorded drive of at least 100 m each day. Every 100 XP earns a level.").font(.footnote)
            }
            Section("Milestones") {
                badge("First outing", "flag", !s.drives.isEmpty)
                badge("First vehicle", "car.side", !app.garage.isEmpty)
                badge("Three days on record", "calendar", s.days.count >= 3)
                badge("100 km recorded", "road.lanes", s.distance >= 100_000)
            }
        }.navigationTitle("Driver record").toolbar(.visible, for: .navigationBar)
    }
    func badge(_ name: String, _ icon: String, _ earned: Bool) -> some View {
        HStack { Label(name, systemImage: icon); Spacer(); Image(systemName: earned ? "checkmark.seal.fill" : "lock").accessibilityLabel(earned ? "Earned" : "Locked") }
    }
}

