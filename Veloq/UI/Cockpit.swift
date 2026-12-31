import SwiftUI

struct SpeedDial: View {
    @Environment(\.palette) var p
    let speed: Double?
    let units: UnitSystem
    let style: DialStyle
    var label = "Ground speed"

    var body: some View {
        let value = speed.map(units.speed)
        let ceiling = max(units == .metric ? 160.0 : 100.0, ceil((value ?? 0) / 20) * 20)
        ZStack {
            if style != .digital {
                Canvas { ctx, size in
                    let w = size.width, h = size.height
                    let center = CGPoint(x: w / 2, y: h * 0.88)
                    let r = min(w * 0.43, h * 0.80)
                    func point(_ n: Double, inset: CGFloat) -> CGPoint {
                        if style == .rail { return CGPoint(x: 14 + (w - 28) * n, y: 28 + inset) }
                        let angle: Double = (195 + 150 * n) * Double.pi / 180
                        let dx: Double = cos(angle)
                        let dy: Double = sin(angle)
                        return CGPoint(x: center.x + (r - inset) * CGFloat(dx), y: center.y + (r - inset) * CGFloat(dy))
                    }
                    for i in 0...60 {
                        let n = Double(i) / 60, major = i % 15 == 0, medium = i % 5 == 0
                        var tick = Path()
                        tick.move(to: point(n, inset: 0))
                        tick.addLine(to: point(n, inset: major ? 15 : medium ? 10 : 5))
                        let lit = value.map { Double($0) / ceiling >= n } ?? false
                        ctx.stroke(tick, with: .color(lit ? p.accent : major ? p.ink : p.muted.opacity(0.62)), lineWidth: major ? 2 : 1)
                        if major {
                            let text = Text(String(Int(ceiling * n))).font(.system(size: 9, weight: .medium, design: .monospaced)).foregroundStyle(p.muted)
                            ctx.draw(text, at: point(n, inset: style == .rail ? 25 : 29))
                        }
                    }
                    if let value {
                        var needle = Path()
                        let n = min(1, max(0, value / ceiling))
                        needle.move(to: point(n, inset: -4))
                        needle.addLine(to: point(n, inset: 20))
                        ctx.stroke(needle, with: .color(p.accent), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    }
                }.accessibilityHidden(true)
            }
            VStack(spacing: 0) {
                Text(reading(value)).font(.system(size: style == .digital ? 100 : 80, weight: .heavy, design: .rounded))
                    .monospacedDigit().tracking(-5).minimumScaleFactor(0.5)
                Text(units.speedLabel.uppercased()).font(.caption.bold()).tracking(2).foregroundStyle(p.muted)
            }.offset(y: style == .digital ? -3 : 17)
            VStack { Spacer(); Caption(label).foregroundStyle(p.muted) }
        }.frame(height: 202).accessibilityElement(children: .ignore)
            .accessibilityLabel(label).accessibilityValue(value.map { reading($0) + " " + units.speedLabel } ?? "Unavailable")
            .accessibilityIdentifier("speed-instrument")
    }
}

struct Cockpit: View {
    @EnvironmentObject var app: Recorder
    @Environment(\.palette) var p
    @State private var endConfirmation = false
    @State private var recenter = 0
    @State private var showingSettings = false
    @Environment(\.openURL) private var openURL
    private var moving: Bool { app.current?.state == .recording && (app.indicatedSpeed ?? 0) >= 3 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Caption("Drive console").foregroundStyle(p.muted)
                        Text(app.current?.automaticCandidate == true ? "Detected trip" :
                             ((app.current.map { $0.vehicleName.nonempty ?? "Open drive" }) ?? app.vehicle?.name ?? "Open drive")).font(.title2.bold())
                    }
                    Spacer()
                    if app.current == nil {
                        Button { showingSettings = true } label: { Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44) }.accessibilityLabel("Dashboard settings")
                    }
                }
                TimelineView(.periodic(from: .now, by: 1)) { clock in
                    let point = app.fresh(clock.date)
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label(app.current?.automaticCandidate == true ?
                                  (app.current?.state == .recording ? "Private draft" : "Review pending") :
                                  (app.current?.state == .recording ? "Recording" : app.current == nil ? "Standby" : "Paused"),
                                  systemImage: app.current?.state == .recording ? "record.circle" : "circle.dashed")
                                .foregroundStyle(p.accent)
                            Spacer()
                            Label(point.map { "±" + reading($0.accuracy) + " m" } ?? (app.current?.state == .recording ? "Seeking GPS" : "GPS idle"),
                                  systemImage: "antenna.radiowaves.left.and.right").foregroundStyle(p.muted)
                                .accessibilityIdentifier(point == nil ? "gps-pending" : "gps-fix")
                        }.font(.caption.weight(.semibold))
                        SpeedDial(speed: point == nil ? nil : app.indicatedSpeed, units: app.prefs.units, style: app.prefs.dial,
                                  label: point?.source == .position ? "Position estimate" : "Ground speed")
                    }.padding(16).background(p.panel, in: RoundedRectangle(cornerRadius: 12))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 16)], alignment: .leading, spacing: 16) {
                        ForEach(app.prefs.widgets, id: \.self) { item in metric(item, point: point, now: clock.date) }
                    }.padding(.vertical, 4)
                }
                if app.current == nil {
                    VehiclePicker()
                    PrimaryAction(title: app.waiting ? "Waiting for permission" : "Start recording", icon: "record.circle", action: app.startOrResume)
                        .disabled(app.waiting || !app.storeReady)
                    DriveStartOptions()
                } else if let drive = app.current, drive.automaticCandidate == true {
                    if drive.state == .paused {
                        AutomaticDriveReview(drive: drive)
                    } else {
                        Label("Detected motion · private draft", systemImage: "lock.shield")
                            .font(.headline)
                        Text("No sharing, map tiles or history yet. Veloq pauses for review after a sustained stop. If you are a passenger, pause and discard when safe.")
                            .font(.footnote).foregroundStyle(p.muted)
                        PrimaryAction(title: "Pause detected trip", icon: "pause.fill", action: app.pause)
                    }
                    if app.reducedAccuracy {
                        Text("Precise Location is off. The recorded route may be incomplete.")
                            .font(.footnote).foregroundStyle(p.muted)
                    }
                } else {
                    if app.reducedAccuracy {
                        Button("Enable Precise Location in Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }.font(.callout)
                    }
                    if app.recovered {
                        Label("Recovered at the last saved sample. Resume or save this drive.", systemImage: "arrow.counterclockwise")
                            .font(.callout).foregroundStyle(p.muted)
                    }
                    HStack(spacing: 12) {
                        let paused = app.current?.state == .paused
                        Button { paused ? app.startOrResume() : app.pause() } label: {
                            Label(paused ? "Resume" : "Pause", systemImage: paused ? "play.fill" : "pause.fill")
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }.background(p.panel, in: RoundedRectangle(cornerRadius: 7))
                        Button { endConfirmation = true } label: {
                            Label("End drive", systemImage: "stop.fill").frame(maxWidth: .infinity, minHeight: 48)
                        }.background(p.accent, in: RoundedRectangle(cornerRadius: 7)).foregroundStyle(p.buttonInk)
                    }.buttonStyle(.plain).font(.headline)
                    ZStack(alignment: .topTrailing) {
                        RouteMap(points: app.route, look: app.prefs.map, headingUp: app.prefs.headingUp, live: true, recenter: recenter)
                        Button { recenter += 1 } label: { Image(systemName: "location.fill").padding(13).background(.regularMaterial, in: Circle()) }
                            .accessibilityLabel("Recenter map").padding(8)
                    }.frame(height: 215).clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }.padding(18)
        }.background(p.paper).navigationTitle("Drive").toolbar(.hidden, for: .navigationBar)
            .toolbar(moving ? .hidden : .visible, for: .tabBar)
            .sheet(isPresented: $showingSettings) { SettingsView() }
            .confirmationDialog("Save this drive to history?", isPresented: $endConfirmation, titleVisibility: .visible) {
                Button("Save and end drive", action: app.end)
                Button("Keep recording", role: .cancel) {}
            }
    }
    func metric(_ item: Instrument, point: TrackPoint?, now: Date) -> DataCell {
        let u = app.prefs.units, d = app.current
        let value: String, unit: String
        switch item {
        case .distance: value = reading(u.length(d?.distance ?? 0), digits: 2); unit = u.distanceLabel
        case .elapsed:
            value = duration((d?.seconds ?? 0) + (d?.state == .recording ? max(0, now.timeIntervalSince(d!.checkpoint)) : 0)); unit = ""
        case .mean: value = reading(d?.meanSpeed.map(u.speed)); unit = u.speedLabel
        case .peak: value = reading(d?.peak.map(u.speed)); unit = u.speedLabel
        case .heading: value = reading(point?.course); unit = "°"
        case .altitude: value = reading(point?.altitude.map(u.height)); unit = u.heightLabel
        case .climb: value = reading(u.height(d?.climb ?? 0)); unit = u.heightLabel
        case .acceleration: value = reading(point?.acceleration, digits: 1); unit = "m/s²"
        case .brake: value = reading(point?.acceleration.map { max(0, -$0) }, digits: 1); unit = "m/s²"
        case .lateral: value = reading(point?.lateralG, digits: 2); unit = "g est."
        }
        return DataCell(label: item.rawValue, value: value, unit: unit)
    }
}

extension String { var nonempty: String? { isEmpty ? nil : self } }

struct VehiclePicker: View {
    @EnvironmentObject var app: Recorder
    @Environment(\.palette) var p
    var body: some View {
        if !app.garage.isEmpty {
            HStack {
                Label("Vehicle", systemImage: "car.side").font(.subheadline)
                Spacer()
                Picker("Vehicle", selection: $app.prefs.activeVehicle) {
                    Text("Unassigned").tag(nil as UUID?)
                    ForEach(app.garage) { Text($0.name).tag(Optional($0.id)) }
                }.labelsHidden()
            }.padding(.horizontal, 12).background(p.panel, in: RoundedRectangle(cornerRadius: 7))
        }
    }
}

