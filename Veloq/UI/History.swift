import SwiftUI
import Charts

struct DriveRow: View {
    @EnvironmentObject var app: Recorder
    @Environment(\.palette) var p
    var drive: Drive
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                Text(drive.name).font(.headline)
                Text([drive.vehicleName.nonempty ?? "Open drive", duration(drive.seconds)].joined(separator: " · ")).font(.caption).foregroundStyle(p.muted)
            }
            Spacer()
            Text(reading(app.prefs.units.length(drive.distance), digits: 2) + " " + app.prefs.units.distanceLabel).font(.callout.monospacedDigit())
        }.padding(.vertical, 4).accessibilityElement(children: .combine)
    }
}
struct HistoryView: View {
    @EnvironmentObject var app: Recorder
    @State private var search = ""
    @State private var vehicle = ""
    @State private var days = 0
    @State private var minutes = 0
    @State private var distance = 0
    @State private var filter = false
    var filtered: [Drive] {
        app.history.filter { d in
            (search.isEmpty || [d.name,d.vehicleName,d.notes].joined(separator: " ").localizedCaseInsensitiveContains(search))
            && (vehicle.isEmpty || d.vehicleID?.uuidString == vehicle)
            && (days == 0 || d.started >= Calendar.current.date(byAdding: .day, value: -days, to: .now)!)
            && d.seconds >= Double(minutes * 60) && app.prefs.units.length(d.distance) >= Double(distance)
        }
    }
    var body: some View {
        List {
            if filtered.isEmpty {
                ContentUnavailableView(app.history.isEmpty ? "No drives yet" : "No matching drives", systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                                       description: Text(app.history.isEmpty ? "Save a drive to inspect its route and instruments." : "Adjust your search or filters."))
            }
            ForEach(filtered) { d in NavigationLink { DriveDetail(id: d.id) } label: { DriveRow(drive: d) } }
        }.listStyle(.plain).navigationTitle("History").searchable(text: $search, prompt: "Title, vehicle or notes")
            .toolbar {
                Button { filter = true } label: { Label("Filter drives", systemImage: days + distance + minutes > 0 || !vehicle.isEmpty ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle") }
            }.sheet(isPresented: $filter) {
                NavigationStack {
                    Form {
                        Picker("Recorded", selection: $days) { Text("Any date").tag(0); Text("Last 7 days").tag(7); Text("Last 30 days").tag(30); Text("Last year").tag(365) }
                        Picker("Vehicle", selection: $vehicle) {
                            Text("All vehicles").tag("")
                            ForEach(savedCars, id: \.id) { Text($0.name).tag($0.id) }
                        }
                        Stepper("At least " + String(distance) + " " + app.prefs.units.distanceLabel, value: $distance, in: 0...10000)
                        Stepper("At least " + String(minutes) + " min", value: $minutes, in: 0...1440, step: 5)
                        Button("Clear filters") { days = 0; minutes = 0; distance = 0; vehicle = "" }
                    }.navigationTitle("Filter drives").navigationBarTitleDisplayMode(.inline).toolbar { Button("Done") { filter = false } }
                }.presentationDetents([.medium,.large])
            }
    }
    struct CarOption { var id: String; var name: String }
    var savedCars: [CarOption] {
        var seen = Set<UUID>()
        return app.history.compactMap { d in
            guard let id = d.vehicleID, seen.insert(id).inserted else { return nil }
            return CarOption(id: id.uuidString, name: d.vehicleName)
        }
    }
}

struct DriveDetail: View {
    @EnvironmentObject var app: Recorder
    @Environment(\.palette) var p
    @Environment(\.dismiss) var dismiss
    var id: UUID
    @State private var points: [TrackPoint] = []
    @State private var courseRuns: [CourseAnalysis.Run] = []
    @State private var metric = TraceColor.speed
    @State private var index = 0
    @State private var playing = false
    @State private var editing = false
    @State private var deleting = false
    @State private var title = ""
    @State private var notes = ""
    @State private var exporting = false
    @State private var document = RouteDocument()
    var body: some View {
        Group {
            if let d = app.history.first(where: { $0.id == id }) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Caption(d.vehicleName.nonempty ?? "Open drive").foregroundStyle(p.muted)
                        Text(d.name).font(.title.bold())
                        if !d.notes.isEmpty { Text(d.notes).foregroundStyle(p.muted) }
                        if points.isEmpty {
                            ContentUnavailableView("No route samples", systemImage: "antenna.radiowaves.left.and.right", description: Text("This drive ended before a usable GPS fix arrived."))
                        } else { inspection }
                        let u = app.prefs.units
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130))], alignment: .leading, spacing: 15) {
                            DataCell(label: "Distance", value: reading(u.length(d.distance), digits: 2), unit: u.distanceLabel)
                            DataCell(label: "Elapsed", value: duration(d.seconds))
                            DataCell(label: "Moving", value: duration(d.moving))
                            DataCell(label: "Moving average", value: reading(d.meanSpeed.map(u.speed)), unit: u.speedLabel)
                            DataCell(label: "Peak speed", value: reading(d.peak.map(u.speed)), unit: u.speedLabel)
                            DataCell(label: "Ascent", value: reading(u.height(d.climb)), unit: u.heightLabel)
                            DataCell(label: "Peak braking", value: reading(d.hardestBrake, digits: 1), unit: "m/s²")
                        }
                        if d.courseSession == true { CourseRecap(runs: courseRuns) }
                    }.padding(18)
                }.navigationTitle("Drive record").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Menu {
                        Button("Edit title and notes") { title = d.title; notes = d.notes; editing = true }
                        Button("Export GPX") { document = RouteDocument(text: RouteExport.gpx(points), ext: "gpx"); exporting = true }
                        Button("Export CSV") { document = RouteDocument(text: RouteExport.csv(points), ext: "csv"); exporting = true }
                        Button("Delete drive", role: .destructive) { deleting = true }
                    } label: {
                        Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }.accessibilityLabel("Drive actions").accessibilityIdentifier("drive-actions") }
                    .fileExporter(isPresented: $exporting, document: document, contentType: document.type, defaultFilename: "Veloq-" + String(id.uuidString.prefix(8)) + "." + document.ext) {
                        if case .failure(let error) = $0 { app.message = error.localizedDescription }
                    }
                    .confirmationDialog("Delete this drive and its samples?", isPresented: $deleting, titleVisibility: .visible) {
                        Button("Delete drive", role: .destructive) { app.remove(d); if !app.history.contains(where: { $0.id == id }) { dismiss() } }
                    }
                    .sheet(isPresented: $editing) {
                        NavigationStack { Form { TextField("Title", text: $title); TextField("Notes", text: $notes, axis: .vertical) }
                            .navigationTitle("Edit drive").toolbar {
                                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { editing = false } }
                                ToolbarItem(placement: .confirmationAction) { Button("Save") { var edit = d; edit.title = title; edit.notes = notes; app.edit(edit); editing = false } }
                            }
                        }.presentationDetents([.medium,.large])
                    }
            }
        }.task(id: id) {
            points = app.points(id)
            if let drive = app.history.first(where: { $0.id == id }) {
                courseRuns = CourseAnalysis.runs(drive: drive, points: points)
            }
        }
            .task(id: playing) {
                guard playing else { return }
                let wall = Date(), start = points[index].time
                while !Task.isCancelled && index + 1 < points.count {
                    try? await Task.sleep(for: .milliseconds(100))
                    if Task.isCancelled { return }
                    let time = start.addingTimeInterval(Date().timeIntervalSince(wall) * 8)
                    while index + 1 < points.count && points[index + 1].time <= time { index += 1 }
                }
                playing = false
            }
    }
    @ViewBuilder var inspection: some View {
        let u = app.prefs.units
        let point = points[min(index, points.count - 1)]
        Picker("Route coloring", selection: $metric) { ForEach(TraceColor.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.menu)
        RouteMap(points: points, look: app.prefs.map, metric: metric, selected: index).frame(height: 230).clipShape(RoundedRectangle(cornerRadius: 10))
        Text(legend).font(.caption).foregroundStyle(p.muted)
        HStack {
            Button { if index == points.count - 1 { index = 0 }; playing.toggle() } label: { Image(systemName: playing ? "pause.fill" : "play.fill").frame(width: 44, height: 44) }
                .accessibilityLabel(playing ? "Pause playback" : "Play timeline at eight times speed").disabled(points.count < 2)
            Slider(value: Binding(get: { Double(index) }, set: { playing = false; index = Int($0) }), in: 0...Double(max(1,points.count - 1)), step: 1)
                .disabled(points.count < 2).accessibilityLabel("Selected sample")
            Text("8×").font(.caption.monospaced())
        }
        HStack { DataCell(label: "Sample", value: point.time.formatted(date: .omitted, time: .standard))
            DataCell(label: metric.rawValue, value: reading(display(point), digits: 1), unit: chartUnit) }
        Text("GPS ±" + reading(point.accuracy) + " m · " + (point.source?.rawValue ?? "speed unavailable")).font(.caption).foregroundStyle(p.muted)
        TraceChart(points: points, metric: metric, units: u, selected: point.time)
    }
    var legend: String {
        let u = app.prefs.units
        let limits: String
        switch metric {
        case .speed: limits = reading(u.speed(5)) + " / " + reading(u.speed(15)) + " " + u.speedLabel
        case .elevation: limits = reading(u.height(100)) + " / " + reading(u.height(500)) + " " + u.heightLabel
        case .acceleration: limits = "−0.5 / +0.5 m/s²"
        case .braking: limits = "0.3 / 1.5 m/s²"
        }
        return "Teal → orange → pink at " + limits + ". Dashed gray marks missing data."
    }
    var chartUnit: String { metric == .speed ? app.prefs.units.speedLabel : metric == .elevation ? app.prefs.units.heightLabel : "m/s²" }
    func display(_ p: TrackPoint) -> Double? { converted(p, metric: metric, units: app.prefs.units) }
}
private func converted(_ p: TrackPoint, metric: TraceColor, units: UnitSystem) -> Double? {
    metric.value(p).map { metric == .speed ? units.speed($0) : metric == .elevation ? units.height($0) : $0 }
}
private struct TraceChart: View {
    let points: [TrackPoint]
    let metric: TraceColor
    let units: UnitSystem
    let selected: Date
    struct Mark: Identifiable { var id: Date; var value: Double; var run: Int }
    @State private var marks: [Mark] = []
    private struct ChartInput: Equatable { let first: Date?; let count: Int; let metric: TraceColor; let units: UnitSystem }
    private func prepareMarks() -> [Mark] {
        var result: [Mark] = [], bucket: [Mark] = []
        var run = 0, previous: Int?
        let stride = max(1, Int(ceil(Double(points.count) / 220)))
        func flush() {
            guard let first = bucket.first, let last = bucket.last,
                  let low = bucket.min(by: { $0.value < $1.value }),
                  let high = bucket.max(by: { $0.value < $1.value }) else { return }
            for mark in [first, low, high, last].sorted(by: { $0.id < $1.id }) where result.last?.id != mark.id {
                result.append(mark)
            }
            bucket.removeAll(keepingCapacity: true)
        }
        for p in points {
            guard let number = converted(p, metric: metric, units: units) else { flush(); previous = nil; continue }
            if previous != p.segment { flush(); run += 1 }
            previous = p.segment
            bucket.append(Mark(id: p.time, value: number, run: run))
            if bucket.count == stride { flush() }
        }
        flush()
        return result
    }
    var body: some View {
        Chart {
            ForEach(marks) { mark in
                LineMark(x: .value("Time", mark.id), y: .value(metric.rawValue, mark.value), series: .value("Segment", mark.run)).foregroundStyle(Color.accentColor)
            }
            RuleMark(x: .value("Selected", selected)).foregroundStyle(.secondary).lineStyle(StrokeStyle(lineWidth: 1, dash: [3]))
        }.frame(height: 140).accessibilityLabel(metric.rawValue + " over time")
            .task(id: ChartInput(first: points.first?.time, count: points.count, metric: metric, units: units)) { marks = prepareMarks() }
    }
}

