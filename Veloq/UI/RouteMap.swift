import SwiftUI
import MapKit

enum TraceColor: String, CaseIterable {
    case speed = "Speed", elevation = "Elevation", acceleration = "Acceleration", braking = "Braking"
    func value(_ p: TrackPoint) -> Double? {
        switch self {
        case .speed: return p.speed
        case .elevation: return p.altitude
        case .acceleration: return p.acceleration
        case .braking: return p.acceleration.map { max(0, -$0) }
        }
    }
}
extension TrackPoint {
    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}
struct RouteMap: UIViewRepresentable {
    @EnvironmentObject private var recorder: Recorder
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.colorSchemeContrast) private var contrast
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
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> MKMapView {
        let view = MKMapView()
        view.delegate = context.coordinator
        view.showsCompass = true
        return view
    }
    func updateUIView(_ map: MKMapView, context: Context) {
        let c = context.coordinator
        c.live = live
        let changed = c.first != points.first?.time || c.count > points.count || c.metric != metric
        let newLook = c.look != look
        if newLook {
            if look == .satellite {
                let hybrid = MKHybridMapConfiguration(elevationStyle: .flat)
                hybrid.pointOfInterestFilter = .excludingAll
                map.preferredConfiguration = hybrid
            } else {
                let street = MKStandardMapConfiguration(
                    elevationStyle: look == .perspective ? .realistic : .flat,
                    emphasisStyle: look == .simple ? .muted : .default
                )
                street.pointOfInterestFilter = .excludingAll
                map.preferredConfiguration = street
            }
            map.overrideUserInterfaceStyle = look == .dark ? .dark : .unspecified
            c.look = look
        }
        // Repaint existing lines without refetching or resegmentation of a long drive.
        let bold = (recorder.prefs.boldRoute ?? false) || contrast == .increased
        if bold != c.bold || differentiateWithoutColor != c.differentiate {
            c.bold = bold
            c.differentiate = differentiateWithoutColor
            for case let line as MKPolyline in map.overlays {
                if let renderer = map.renderer(for: line) as? MKPolylineRenderer {
                    c.style(renderer, band: line.title)
                    renderer.setNeedsDisplay()
                }
            }
        }
        let followDistance = recorder.prefs.mapDistance ?? .normal
        let cameraSettingsChanged = newLook || followDistance != c.distance || headingUp != c.headingUp
        c.distance = followDistance
        c.headingUp = headingUp
        if changed {
            map.removeOverlays(map.overlays)
            c.tail = []
            c.count = 0
            c.first = points.first?.time
            c.metric = metric
        }
        let newData = points.count != c.count
        if newData || changed {
            // Extend the last live block. Completed blocks stay on the map.
            if live { map.removeOverlays(c.tail); c.tail = [] }
            let tailStart = 1 + max(0, points.count - 1) / 64 * 64
            var coords: [CLLocationCoordinate2D] = []
            var band = -2
            var lastEdge = 0
            func flush() {
                guard coords.count > 1 else { return }
                let line = MKPolyline(coordinates: coords, count: coords.count)
                line.title = String(band)
                map.addOverlay(line)
                if live && lastEdge >= tailStart { c.tail.append(line) }
            }
            let lower = live ? 1 + max(0, c.count - 1) / 64 * 64 : max(1, c.count)
            if lower < points.count {
                for i in lower..<points.count {
                    let a = points[i-1], b = points[i]
                    if a.segment != b.segment { flush(); coords = []; band = -2; continue }
                    let next = live ? 2 : Self.band(metric.value(b), metric: metric)
                    if next != band || coords.isEmpty || (live && (i - 1).isMultiple(of: 64)) {
                        flush(); coords = [a.coordinate]; band = next
                    }
                    coords.append(b.coordinate)
                    lastEdge = i
                }
            }
            flush()
            c.count = points.count
        }
        let requested = c.centerToken != recenter
        c.centerToken = recenter
        if requested { c.follow = true }
        if let index = selected ?? (live && !points.isEmpty ? points.count - 1 : nil), points.indices.contains(index) {
            let pos = points[index]
            c.course = pos.course
            if c.pin == nil {
                let pin = MKPointAnnotation()
                pin.title = live ? "Last recorded fix" : "Selected sample"
                pin.coordinate = pos.coordinate
                c.pin = pin
                map.addAnnotation(pin)
            }
            c.pin?.coordinate = pos.coordinate
            c.updateMarker(on: map)
            if live && (requested || ((newData || cameraSettingsChanged) && c.follow)) {
                let camera = MKMapCamera(lookingAtCenter: pos.coordinate, fromDistance: followDistance.meters, pitch: look == .perspective ? 50 : 0, heading: headingUp ? (pos.course ?? map.camera.heading) : 0)
                map.setCamera(camera, animated: recorder.prefs.animations && !changed && !UIAccessibility.isReduceMotionEnabled)
            }
        } else if let pin = c.pin { map.removeAnnotation(pin); c.pin = nil }
        if !live && (changed || newData || newLook), let first = points.first {
            // A road trip crossing +/-180 should frame the local route, not the globe.
            let anchor = MKMapPoint(first.coordinate), world = MKMapRect.world.width
            var rect = MKMapRect(origin: anchor, size: MKMapSize(width: 1, height: 1))
            for point in points {
                var position = MKMapPoint(point.coordinate)
                position.x += ((anchor.x - position.x) / world).rounded() * world
                rect = rect.union(.init(origin: position, size: .init(width: 1, height: 1)))
            }
            let pad = max(220, max(rect.width, rect.height) * 0.12)
            map.setVisibleMapRect(rect.insetBy(dx: -pad, dy: -pad), edgePadding: .init(top: 20, left: 12, bottom: 20, right: 12), animated: false)
            if look == .perspective {
                let flat = map.camera
                let camera = MKMapCamera(lookingAtCenter: flat.centerCoordinate,
                                         fromDistance: flat.centerCoordinateDistance * 1.3,
                                         pitch: 35, heading: flat.heading)
                map.setCamera(camera, animated: false)
            }
        }
    }
    static func band(_ value: Double?, metric: TraceColor) -> Int {
        guard let value else { return -1 }
        let cuts: [Double]
        switch metric { case .speed: cuts = [5, 15]; case .elevation: cuts = [100, 500]; case .acceleration: cuts = [-0.5, 0.5]; case .braking: cuts = [0.3, 1.5] }
        return value < cuts[0] ? 0 : value < cuts[1] ? 1 : 2
    }
    final class Coordinator: NSObject, MKMapViewDelegate {
        var count = 0, centerToken = 0
        var first: Date?
        var look: MapLook?
        var distance: MapFollowDistance?
        var headingUp = false
        var bold = false
        var differentiate = false
        var metric: TraceColor?
        var pin: MKPointAnnotation?
        var tail: [MKPolyline] = []
        var follow = true
        var live = false
        var course: Double?
        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard annotation is MKPointAnnotation else { return nil }
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: "sample") ?? MKAnnotationView(annotation: annotation, reuseIdentifier: "sample")
            view.annotation = annotation
            view.canShowCallout = false
            view.isAccessibilityElement = true
            view.accessibilityLabel = live ? "Last recorded fix" : "Selected sample"
            style(view, on: mapView)
            return view
        }
        func updateMarker(on map: MKMapView) {
            guard let pin, let view = map.view(for: pin) else { return }
            style(view, on: map)
        }
        private func style(_ view: MKAnnotationView, on map: MKMapView) {
            let directional = live && course != nil
            let symbol = directional ? "location.north.circle.fill" : "circle.inset.filled"
            let size: CGFloat = live ? 25 : 14
            let config = UIImage.SymbolConfiguration(pointSize: size, weight: .bold)
                .applying(UIImage.SymbolConfiguration(paletteColors: [.white, .systemPink]))
            view.image = UIImage(systemName: symbol, withConfiguration: config)
            view.transform = directional ? CGAffineTransform(rotationAngle: ((course ?? 0) - map.camera.heading) * .pi / 180) : .identity
        }
        func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) { updateMarker(on: mapView) }
        func mapView(_ map: MKMapView, regionWillChangeAnimated animated: Bool) {
            let gestures = map.subviews.flatMap { $0.gestureRecognizers ?? [] }
            if gestures.contains(where: { $0.state == .began || $0.state == .changed }) { follow = false }
        }
        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let line = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let r = MKPolylineRenderer(polyline: line)
            style(r, band: line.title)
            return r
        }
        func style(_ r: MKPolylineRenderer, band: String?) {
            r.lineDashPattern = nil
            switch band {
            case "0": r.strokeColor = .systemTeal
            case "1": r.strokeColor = .systemOrange
            case "2": r.strokeColor = .systemPink
            default: r.strokeColor = .systemGray; r.lineDashPattern = [3, 5]
            }
            let base: CGFloat = bold ? 7 : 4
            // Low, medium and high readings remain distinct without color. The
            // selected value is also available as text beside the history scrubber.
            let multiplier: CGFloat
            switch band { case "0": multiplier = 0.75; case "2": multiplier = 1.65; default: multiplier = 1 }
            r.lineWidth = base * (differentiate && !live ? multiplier : 1)
            r.lineCap = .round
            r.lineJoin = .round
        }
    }
}

