import SwiftUI
import UIKit
import MapLibre
import CoreLocation

/// A single entry point for live and recorded maps. Apple remains a complete
/// option and an honest fallback; no preference or recording is changed.
struct RouteMap: View {
    @EnvironmentObject private var recorder: Recorder
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var failed = false
    @State private var ready = false
    @State private var retry = 0
    var points: [TrackPoint]
    var look: MapLook
    var headingUp = false
    var live = false
    var recenter = 0
    var metric: TraceColor = .speed
    var selected: Int?

    init(points: [TrackPoint], look: MapLook, headingUp: Bool = false, live: Bool = false,
         recenter: Int = 0, metric: TraceColor = .speed, selected: Int? = nil) {
        self.points = points; self.look = look; self.headingUp = headingUp
        self.live = live; self.recenter = recenter; self.metric = metric; self.selected = selected
    }

    #if DEBUG
    private var fixture: Bool {
        let args = ProcessInfo.processInfo.arguments
        return recorder.laboratory && args.contains("-ui-isolated") && args.contains("-ui-replay") && args.contains("-ui-map-local-fixture")
    }
    private var isolated: Bool {
        recorder.laboratory || ProcessInfo.processInfo.arguments.contains("-ui-isolated")
    }
    #else
    private var fixture: Bool { false }
    private var isolated: Bool { false }
    #endif
    private var consent: Bool { recorder.prefs.usesExternalMapTiles }
    private var network: Bool { consent && !isolated && !fixture }
    private var key: String { "\(look.rawValue)-\(consent)-\(network)-\(fixture)" }
    // Generate each purely local style JSON once, not on each GPS fix.
    private static let styles: [String: String] = {
        var result: [String: String] = [:]
        for look in MapLook.allCases where look.isCustom {
            for network in [false, true] {
                result["\(look.rawValue)-\(network)"] = try? CustomMapStyle.json(look: look, network: network)
            }
        }
        return result
    }()
    private var style: String? { Self.styles["\(look.rawValue)-\(network)"] }
    private var accent: UInt32 { CustomMapPalette.accent(look, recorder.prefs.routeAccent) }
    private var bold: Bool { (recorder.prefs.boldRoute ?? false) || contrast == .increased }

    var body: some View {
        Group {
            if !look.isCustom {
                apple(look)
            } else if !consent {
                apple(.dark).overlay(alignment: .topLeading) {
                    notice("Apple map · Enable custom map tiles in Settings")
                }
            } else if isolated && !fixture {
                apple(.dark).overlay(alignment: .topLeading) { notice("Apple map · Isolated rehearsal") }
            } else if !points.allSatisfy(MapRouteGeometry.supports) {
                apple(.dark).overlay(alignment: .topLeading) { notice("Outside custom map coverage · Apple map") }
            } else if points.isEmpty {
                ZStack {
                    Color(uiColor: UIColor.veloqMap(0x171B22))
                    Text("Waiting for a recorded location").font(.caption).foregroundStyle(.white.opacity(0.75))
                }
            } else if let style, !failed {
                CustomRouteMap(points: points, styleJSON: style, look: look, network: network,
                               live: live, headingUp: headingUp, recenter: recenter,
                               metric: metric, selected: selected, accent: accent, bold: bold,
                               differentiate: differentiate, distance: recorder.prefs.mapDistance ?? .normal,
                               units: recorder.prefs.units, animate: recorder.prefs.animations && !reduceMotion,
                               onReady: { ready = true }, onFailure: { failed = true; ready = false })
                    .id("\(key)-\(retry)")
                    .accessibilityIdentifier("custom-map-native")
                    .overlay(alignment: .topLeading) {
                        if !ready { notice(fixture ? "Local map fixture" : "Loading custom map…") }
                    }
                    .overlay(alignment: .bottomLeading) {
                        if network { attribution }
                        else { notice("Local renderer fixture · No basemap requests").accessibilityIdentifier(ready ? "custom-map-ready" : "custom-map-provider") }
                    }
            } else {
                apple(.dark).overlay(alignment: .topLeading) {
                    HStack(spacing: 6) {
                        notice("Custom map unavailable · Apple map")
                        Button("Retry") { retry += 1; failed = false; ready = false }
                            .font(.caption2.bold()).foregroundStyle(.white)
                            .padding(7).background(.black.opacity(0.8), in: Capsule())
                            .accessibilityLabel("Retry custom map")
                    }.padding(4)
                }
            }
        }.onChange(of: key) { _, _ in
            failed = false
            ready = false
        }
    }

    private func apple(_ map: MapLook) -> some View {
        AppleRouteMap(points: points, look: map, headingUp: headingUp, live: live,
                      recenter: recenter, metric: metric, selected: selected)
            .accessibilityIdentifier("apple-map-native")
    }

    private func notice(_ text: String) -> some View {
        Text(text).font(.caption2.weight(.medium)).foregroundStyle(.white)
            .padding(.vertical, 5).padding(.horizontal, 7)
            .background(.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 5))
            .padding(4)
    }

    private var attribution: some View {
        HStack(spacing: 4) {
            Link("OpenFreeMap", destination: URL(string: "https://openfreemap.org")!)
            Link("© OpenMapTiles", destination: URL(string: "https://www.openmaptiles.org/")!)
            Link("© OpenStreetMap contributors", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
        }
        .font(.system(size: 9, weight: .medium))
        .foregroundStyle(.white)
        .padding(4).background(.black.opacity(0.87), in: RoundedRectangle(cornerRadius: 4))
        .padding(3).accessibilityIdentifier(ready ? "custom-map-ready" : "custom-map-provider")
    }
}

/// Renders the Recorder's already accepted positions. No map location
/// manager, route server, navigation, map matching or sensor acquisition.
private struct CustomRouteMap: UIViewRepresentable {
    var points: [TrackPoint]
    var styleJSON: String
    var look: MapLook
    var network: Bool
    var live: Bool
    var headingUp: Bool
    var recenter: Int
    var metric: TraceColor
    var selected: Int?
    var accent: UInt32
    var bold: Bool
    var differentiate: Bool
    var distance: MapFollowDistance
    var units: UnitSystem
    var animate: Bool
    var onReady: () -> Void
    var onFailure: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }
    func makeUIView(context: Context) -> MLNMapView {
        // Supplying a complete local style prevents the SDK from requesting
        // its default demo style, even in the local UI fixture.
        let map = MLNMapView(frame: .zero, styleJSON: styleJSON)
        map.shouldRequestAuthorizationToUseLocationServices = false
        map.showsUserLocation = false
        map.userTrackingMode = .none
        map.disableLocationManager()
        map.prefetchesTiles = false
        map.showsScale = true
        map.scaleBarShouldShowDarkStyles = true
        map.scaleBarUsesMetricSystem = units == .metric
        map.showsCompassView = true
        map.showsLogoView = false  // MapLibre logo is optional; data credits remain visible.
        map.showsAttributionButton = network
        map.maximumZoomLevel = 19
        map.minimumZoomLevel = 1
        map.accessibilityIdentifier = "custom-map-native"
        map.accessibilityLabel = "MapLibre route map"
        map.delegate = context.coordinator
        context.coordinator.begin(map)
        return map
    }
    func updateUIView(_ map: MLNMapView, context: Context) {
        context.coordinator.parent = self
        map.scaleBarUsesMetricSystem = units == .metric
        context.coordinator.update(map)
    }
    static func dismantleUIView(_ map: MLNMapView, coordinator: Coordinator) {
        coordinator.dispose()
        map.delegate = nil
        map.disableLocationManager()
    }

    @MainActor
    final class Coordinator: NSObject, @preconcurrency MLNMapViewDelegate {
        var parent: CustomRouteMap
        private var currentStyle: MLNStyle?
        private var active = true
        private var reportedReady = false
        private var reportedFailure = false
        private var tileErrors = 0
        private var lastGoodTile: Date?
        private var timeout: Task<Void, Never>?
        private var first: Date?
        private var count = 0
        private var metric: TraceColor?
        private var archiveEnd = -1
        private var selection: Int?
        private var markerTime: Date?
        private var paintedAccent: UInt32?
        private var paintedBold: Bool?
        private var paintedDifferentiate: Bool?
        private var follow = true
        private var centered = false
        private var cameraTime: Date?
        private var cameraDistance: MapFollowDistance?
        private var cameraHeading: Bool?
        private var cameraRecenter: Int?
        private var cameraSize: CGSize = .zero

        init(parent: CustomRouteMap) { self.parent = parent }
        func begin(_ map: MLNMapView) {
            updateCamera(map)
            timeout = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(15))
                if !Task.isCancelled, let self, !self.reportedReady { self.fail() }
            }
            update(map)
        }
        func dispose() { active = false; timeout?.cancel() }

        private func fail() {
            guard active, !reportedFailure else { return }
            reportedFailure = true
            timeout?.cancel()
            Task { @MainActor [weak self] in
                guard let self, self.active else { return }
                self.parent.onFailure()
            }
        }
        private func ready() {
            guard active, !reportedFailure, !reportedReady else { return }
            reportedReady = true
            timeout?.cancel()
            Task { @MainActor [weak self] in
                guard let self, self.active else { return }
                self.parent.onReady()
            }
        }

        func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
            configure(style)
            update(mapView)
        }
        func mapViewDidFailLoadingMap(_ mapView: MLNMapView, withError error: Error) {
            fail()
        }
        func mapViewDidFinishRenderingMap(_ mapView: MLNMapView, fullyRendered: Bool) {
            if fullyRendered && currentStyle != nil && (!parent.network || lastGoodTile != nil) { ready() }
        }
        func mapViewDidFinishRenderingFrame(_ mapView: MLNMapView, fullyRendered: Bool) {
            if fullyRendered && currentStyle != nil && (!parent.network || lastGoodTile != nil) { ready() }
        }

        // This low-level SDK observer may run off the main thread. Do not log
        // tile coordinates or route coordinates; update only counters on MainActor.
        nonisolated func mapView(_ mapView: MLNMapView, tileDidTriggerAction operation: MLNTileOperation,
                                 x: Int, y: Int, z: Int, wrap: Int, overscaledZ: Int, sourceID: String) {
            guard sourceID == CustomMapStyle.tileSource else { return }
            let valid = operation == .endParse
            let failed = operation == .error
            guard valid || failed else { return }
            Task { @MainActor [weak self] in
                guard let self, self.active, !self.reportedFailure else { return }
                if valid {
                    self.lastGoodTile = Date(); self.tileErrors = 0
                } else {
                    self.tileErrors += 1
                    // A failed peripheral tile alone doesn't discard a good map.
                    let sinceGood = self.lastGoodTile.map { Date().timeIntervalSince($0) } ?? .infinity
                    if self.tileErrors >= 3 && sinceGood > 5 { self.fail() }
                }
            }
        }
        func mapView(_ mapView: MLNMapView, regionWillChangeAnimated animated: Bool) {
            let gestures = (mapView.gestureRecognizers ?? []) + mapView.subviews.flatMap { $0.gestureRecognizers ?? [] }
            if gestures.contains(where: { $0.state == .began || $0.state == .changed }) { follow = false }
        }
        func mapView(_ mapView: MLNMapView, regionWillChangeWith reason: MLNCameraChangeReason, animated: Bool) {
            // Apple's imported Objective-C bitmask: reset compass + gestures,
            // excluding programmatic (bit 0) camera changes.
            if reason.rawValue & 0x1FE != 0 { follow = false }
        }

        private func configure(_ style: MLNStyle) {
            guard currentStyle !== style else { return }
            currentStyle = style
            archiveEnd = -1; count = 0; first = nil; markerTime = nil
            paintedAccent = nil; paintedBold = nil; paintedDifferentiate = nil
            paint(style)
        }

        private func setSource(_ id: String, collection: [String: Any], style: MLNStyle) -> Bool {
            guard let source = style.source(withIdentifier: id) as? MLNShapeSource,
                  let data = try? JSONSerialization.data(withJSONObject: collection),
                  let shape = try? MLNShape(data: data, encoding: String.Encoding.utf8.rawValue) else {
                fail(); return false
            }
            source.shape = shape
            return true
        }

        func update(_ map: MLNMapView) {
            guard active, !reportedFailure, let style = map.style else { return }
            configure(style)
            let pts = parent.points
            let reset = first != pts.first?.time || count > pts.count || metric != parent.metric
            let newCount = count != pts.count
            let completed = parent.live ? max(0, (pts.count - 1) / 64 * 64) : max(0, pts.count - 1)
            if reset || archiveEnd != completed {
                guard setSource(CustomMapStyle.archiveSource,
                                collection: MapRouteGeometry.lineCollection(pts, from: 1, through: completed,
                                                                            live: parent.live, metric: parent.metric),
                                style: style) else { return }
                archiveEnd = completed
            }
            if reset || newCount {
                guard setSource(CustomMapStyle.tailSource,
                                collection: MapRouteGeometry.lineCollection(pts, from: completed + 1, through: pts.count - 1,
                                                                            live: parent.live, metric: parent.metric),
                                style: style) else { return }
            }
            let index = parent.selected ?? (parent.live && !pts.isEmpty ? pts.count - 1 : nil)
            let time = index.flatMap { pts.indices.contains($0) ? pts[$0].time : nil }
            if reset || selection != index || markerTime != time {
                guard setSource(CustomMapStyle.markerSource,
                                collection: MapRouteGeometry.markers(pts, live: parent.live, selected: parent.selected),
                                style: style) else { return }
                selection = index; markerTime = time
            }
            if paintedAccent != parent.accent || paintedBold != parent.bold || paintedDifferentiate != parent.differentiate {
                paint(style)
            }
            if reset || newCount { first = pts.first?.time; count = pts.count; metric = parent.metric }
            updateCamera(map)
        }

        private func paint(_ style: MLNStyle) {
            let base: Double = parent.bold ? 7 : 4.5
            let color = UIColor.veloqMap(parent.accent)
            for source in [CustomMapStyle.archiveSource, CustomMapStyle.tailSource] {
                for band in CustomMapStyle.routeBands {
                    let multiplier: Double = parent.differentiate && !parent.live ? (band == 0 ? 0.75 : band == 2 ? 1.65 : 1) : 1
                    let width = base * multiplier
                    let inner = band == 3 ? color : UIColor.veloqMap(CustomMapStyle.bandColors[band] ?? 0xA0A0A6)
                    let rim: UIColor = band == 3 && parent.look == .midnight && parent.accent != 0xF5F7FA ? .white : .veloqMap(0x12141C)
                    if let layer = style.layer(withIdentifier: CustomMapStyle.routeLayer(source, band, casing: true)) as? MLNLineStyleLayer {
                        layer.lineWidth = NSExpression(forConstantValue: width + 2.25)
                        layer.lineColor = NSExpression(forConstantValue: rim)
                    }
                    if let layer = style.layer(withIdentifier: CustomMapStyle.routeLayer(source, band, casing: false)) as? MLNLineStyleLayer {
                        layer.lineWidth = NSExpression(forConstantValue: width)
                        layer.lineColor = NSExpression(forConstantValue: inner)
                    }
                }
            }
            for id in ["veloq-start-dot", "veloq-marker-dot"] {
                if let layer = style.layer(withIdentifier: id) as? MLNCircleStyleLayer {
                    layer.circleColor = NSExpression(forConstantValue: color)
                }
            }
            // Arrow image points north; the symbol layer rotates it with the
            // actual recorded heading (and stays a plain dot if unknown).
            style.setImage(headingImage(color), forName: CustomMapStyle.markerImage)
            paintedAccent = parent.accent; paintedBold = parent.bold; paintedDifferentiate = parent.differentiate
        }

        private func headingImage(_ color: UIColor) -> UIImage {
            UIGraphicsImageRenderer(size: CGSize(width: 28, height: 28)).image { context in
                let cg = context.cgContext
                cg.setFillColor(UIColor.veloqMap(0x14161C).cgColor)
                cg.fillEllipse(in: CGRect(x: 1, y: 1, width: 26, height: 26))
                cg.setStrokeColor(UIColor.white.cgColor); cg.setLineWidth(1.8)
                cg.strokeEllipse(in: CGRect(x: 2, y: 2, width: 24, height: 24))
                cg.move(to: CGPoint(x: 14, y: 5))
                cg.addLine(to: CGPoint(x: 21, y: 19))
                cg.addLine(to: CGPoint(x: 14, y: 16))
                cg.addLine(to: CGPoint(x: 7, y: 19)); cg.closePath()
                cg.setFillColor(color.cgColor); cg.fillPath()
            }.withRenderingMode(.alwaysOriginal)
        }

        private func updateCamera(_ map: MLNMapView) {
            guard let last = parent.points.last else { return }
            let size = map.bounds.size
            let resize = size.width > 10 && size.height > 10 && size != cameraSize
            let requested = cameraRecenter != parent.recenter
            if requested { follow = true }
            let settingsChanged = cameraDistance != parent.distance || cameraHeading != parent.headingUp
            let newPosition = cameraTime != last.time
            let width = size.width > 10 ? Double(size.width) : 350
            let height = size.height > 10 ? Double(size.height) : 220
            if parent.live {
                if !centered || requested || (follow && (newPosition || settingsChanged || resize)) {
                    let view = MapViewport.follow(last, distance: parent.distance, height: height)
                    let bearing = parent.headingUp ? (last.course ?? map.direction) : 0
                    map.setCenter(.init(latitude: view.latitude, longitude: view.longitude), zoomLevel: view.zoom,
                                  direction: bearing, animated: centered && parent.animate && !resize)
                    centered = true
                }
            } else if !centered || resize || newPosition, let view = MapViewport.fit(parent.points, width: width, height: height) {
                map.setCenter(.init(latitude: view.latitude, longitude: view.longitude), zoomLevel: view.zoom, animated: false)
                centered = true
            }
            cameraTime = last.time; cameraDistance = parent.distance; cameraHeading = parent.headingUp
            cameraRecenter = parent.recenter; cameraSize = size
        }
    }
}

