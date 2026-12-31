import SwiftUI
import UIKit

/// Summary is private, read-only telemetry, not a score or challenge.
struct DriveRecapSummary: View {
    @Environment(\.palette) private var p
    let drive: Drive
    let points: [TrackPoint]
    let units: UnitSystem
    let share: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Caption("Drive recap").foregroundStyle(p.muted)
                    Text(drive.name).font(.title2.bold())
                    if !drive.title.isEmpty {
                        Text(drive.started.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption).foregroundStyle(p.muted)
                    }
                }
                Spacer(minLength: 8)
                Button(action: share) {
                    Image(systemName: "square.and.arrow.up").font(.title3.weight(.semibold))
                        .frame(width: 48, height: 48)
                        .background(p.paper, in: RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain).accessibilityLabel("Share drive recap")
                    .accessibilityIdentifier("share-drive-recap")
            }
            HStack(spacing: 7) {
                Image(systemName: "car.side").accessibilityHidden(true)
                Text(drive.vehicleName.nonempty ?? "Open drive")
            }.font(.caption.weight(.medium)).foregroundStyle(p.muted)
            Divider()
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .lastTextBaseline, spacing: 16) { distance; elapsed }
                VStack(alignment: .leading, spacing: 14) { distance; elapsed }
            }
            Divider()
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 125))], alignment: .leading, spacing: 16) {
                DataCell(label: "Moving time", value: duration(drive.moving))
                DataCell(label: "Ascent", value: reading(DriveSharePayload.hasElevation(points) ? units.height(drive.climb) : nil), unit: units.heightLabel)
                DataCell(label: "Moving average", value: reading(drive.meanSpeed.map(units.speed)), unit: units.speedLabel)
                DataCell(label: "Peak speed", value: reading(drive.peak.map(units.speed)), unit: units.speedLabel)
                DataCell(label: "Peak braking", value: reading(drive.hardestBrake, digits: 1), unit: "m/s²")
            }
            Text("Measured from recorded samples. Missing readings are shown as a dash.")
                .font(.caption).foregroundStyle(p.muted)
            if !drive.notes.isEmpty {
                Divider()
                Caption("Notes").foregroundStyle(p.muted)
                Text(drive.notes).font(.subheadline)
            }
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(p.panel, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(p.line.opacity(0.55)))
    }

    private var distance: some View {
        VStack(alignment: .leading, spacing: 3) {
            Caption("Distance").foregroundStyle(p.muted)
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text(reading(units.length(drive.distance), digits: 2))
                    .font(.system(.largeTitle, design: .rounded).weight(.bold)).monospacedDigit()
                Text(units.distanceLabel).font(.callout).foregroundStyle(p.muted)
            }.foregroundStyle(p.ink)
        }.frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine).accessibilityLabel("Distance")
            .accessibilityValue(reading(units.length(drive.distance), digits: 2) + " " + units.distanceLabel)
    }

    private var elapsed: some View {
        DataCell(label: "Elapsed", value: duration(drive.seconds))
    }
}

/// Image-only sharing. No URL, GPS data, external API or original photo is
/// passed to the share controller. It opens only after a second explicit tap.
struct DriveSharePreview: View {
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let drive: Drive
    let points: [TrackPoint]
    let units: UnitSystem
    @State private var options = DriveShareOptions()
    @State private var rendered: RenderedCard?
    @State private var activity: CardActivity?
    @State private var failed = false

    private struct RenderedCard {
        let options: DriveShareOptions
        let payload: DriveSharePayload
        let image: UIImage
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let rendered, rendered.options == options {
                        Image(uiImage: rendered.image).resizable().scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .accessibilityLabel(previewLabel(rendered.payload))
                            .accessibilityIdentifier("recap-share-card")
                    } else if failed {
                        ContentUnavailableView("Preview unavailable", systemImage: "exclamationmark.triangle",
                                               description: Text("Close this preview and try sharing again."))
                    } else {
                        Color.clear.aspectRatio(4.0 / 5.0, contentMode: .fit)
                            .overlay { ProgressView("Preparing preview") }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Private by default", systemImage: "lock.shield").font(.headline)
                        Text("Only distance, elapsed time and measured ascent appear initially. Title, notes and speeds are never included.")
                            .font(.footnote).foregroundStyle(p.muted)
                        Divider()
                        Toggle("Include calendar date", isOn: $options.date).accessibilityIdentifier("share-include-date")
                        Toggle("Include vehicle name", isOn: $options.vehicle).accessibilityIdentifier("share-include-vehicle")
                            .disabled(drive.vehicleName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        Toggle("Include route shape", isOn: $options.route).accessibilityIdentifier("share-include-route")
                            .disabled(points.count < 2)
                        Text("Even an unlabeled route outline can reveal familiar roads or locations. Leave it off to share only your selected stats.")
                            .font(.footnote).foregroundStyle(p.muted)
                        if options.route && rendered?.payload.route.isEmpty == true {
                            Text("No usable route outline is available for this drive.").font(.footnote).foregroundStyle(p.muted)
                        }
                    }.padding(16).background(p.panel, in: RoundedRectangle(cornerRadius: 12))
                }.padding(18)
            }.background(p.paper)
                .navigationTitle("Share recap").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Share image", systemImage: "square.and.arrow.up") {
                            guard let rendered, rendered.options == options else { return }
                            activity = CardActivity(image: rendered.image)
                        }.disabled(rendered == nil || rendered?.options != options)
                            .accessibilityIdentifier("recap-share-image")
                    }
                }
                .task(id: options) { renderCurrentOptions() }
                .sheet(item: $activity) { item in CardActivitySheet(image: item.image) }
        }
    }

    private func previewLabel(_ payload: DriveSharePayload) -> String {
        ["Drive recap image", "Distance " + reading(payload.distance.map(units.length), digits: 2) + " " + units.distanceLabel,
         "Elapsed " + (payload.seconds.map(duration) ?? "unavailable"),
         "Ascent " + reading(payload.ascent.map(units.height)) + " " + units.heightLabel,
         payload.day == nil ? "Date hidden" : "Date included",
         payload.vehicle == nil ? "Vehicle hidden" : "Vehicle included",
         payload.route.isEmpty ? "Route hidden" : "Route outline included"].joined(separator: ", ")
    }

    @MainActor private func renderCurrentOptions() {
        let snapshot = options
        let payload = DriveSharePayload(drive: drive, points: points, options: snapshot)
        let palette = Palette(theme: p.theme, tint: p.tint, light: false)
        let card = ShareRecapCard(payload: payload, units: units)
            .environment(\.palette, palette).environment(\.colorScheme, .dark)
            .dynamicTypeSize(.medium).frame(width: 360, height: 450)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        // Re-encode as fresh pixels, with no source attachment metadata.
        guard let data = renderer.uiImage?.pngData(), let image = UIImage(data: data) else {
            rendered = nil; failed = true; return
        }
        failed = false
        rendered = RenderedCard(options: snapshot, payload: payload, image: image)
    }
}

private struct ShareRecapCard: View {
    @Environment(\.palette) private var p
    let payload: DriveSharePayload
    let units: UnitSystem
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center) {
                Brand()
                Spacer()
                Caption("Drive recap").foregroundStyle(p.muted)
            }
            Rectangle().fill(p.accent).frame(height: 2)
            VStack(alignment: .leading, spacing: 4) {
                Caption("Distance").foregroundStyle(p.muted)
                HStack(alignment: .lastTextBaseline, spacing: 7) {
                    Text(reading(payload.distance.map(units.length), digits: 2))
                        .font(.system(size: 57, weight: .semibold, design: .rounded)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.45)
                    Text(units.distanceLabel).font(.title3).foregroundStyle(p.muted)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 22) {
                DataCell(label: "Elapsed", value: payload.seconds.map(duration) ?? "-")
                DataCell(label: "Ascent", value: reading(payload.ascent.map(units.height)), unit: units.heightLabel)
            }
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 8).fill(p.panel)
                // A quiet, geometric card for stats-only sharing. Nothing in
                // the ornament is derived from saved location or motion.
                if payload.route.isEmpty {
                    VStack(alignment: .leading, spacing: 9) {
                        Image(systemName: "road.lanes").font(.system(size: 32, weight: .light)).foregroundStyle(p.accent)
                        Text("Recorded drive").font(.subheadline.weight(.medium))
                        Caption("Trip statistics only").foregroundStyle(p.muted)
                    }.padding(17).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                } else {
                    Canvas { context, size in
                        let side = max(0, min(size.width - 26, size.height - 22))
                        let origin = CGPoint(x: (size.width - side) / 2, y: (size.height - side) / 2)
                        for vertices in payload.route where vertices.count > 1 {
                            var path = Path()
                            for (index, vertex) in vertices.enumerated() {
                                let point = CGPoint(x: origin.x + CGFloat(vertex.x) * side, y: origin.y + CGFloat(vertex.y) * side)
                                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
                            }
                            context.stroke(path, with: .color(p.accent), style: .init(lineWidth: 3, lineCap: .round, lineJoin: .round))
                        }
                    }.padding(.bottom, 24)
                    Caption("Route outline").foregroundStyle(p.muted).padding(10)
                }
            }.frame(maxHeight: .infinity)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(payload.day?.formatted(date: .abbreviated, time: .omitted) ?? "RECORDED TRIP")
                    .font(.caption.weight(.medium)).lineLimit(1)
                Spacer(minLength: 0)
                if let vehicle = payload.vehicle {
                    Text(vehicle).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.65)
                } else {
                    Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                }
            }.foregroundStyle(p.muted)
        }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(p.paper).foregroundStyle(p.ink)
    }
}

private struct CardActivity: Identifiable {
    let id = UUID()
    let image: UIImage
}

private struct CardActivitySheet: UIViewControllerRepresentable {
    let image: UIImage
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [image], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
