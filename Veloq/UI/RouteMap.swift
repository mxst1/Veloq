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
    var points: [TrackPoint]
    var look: MapLook
    var headingUp = false
    var live = false
    var recenter = 0
    var metric: TraceColor = .speed
    var selected: Int?
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> MKMapView {
        let view = MKMapView()
        view.delegate = context.coordinator
        view.showsCompass = true
        view.pointOfInterestFilter = .excludingAll
        return view
    }
    func updateUIView(_ map: MKMapView, context: Context) {
        let c = context.coordinator
        c.live = live
        let changed = c.first != points.first?.time || c.count > points.count || c.metric != metric
        if c.look != look {
            map.mapType = look == .satellite ? .hybridFlyover : look == .simple ? .mutedStandard : .standard
            map.overrideUserInterfaceStyle = look == .dark ? .dark : .unspecified
            c.look = look
        }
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
            if live && (requested || (newData && c.follow)) {
                let camera = MKMapCamera(lookingAtCenter: pos.coordinate, fromDistance: 850, pitch: look == .perspective ? 50 : 0, heading: headingUp ? (pos.course ?? 0) : 0)
                map.setCamera(camera, animated: !changed && !UIAccessibility.isReduceMotionEnabled)
            }
        } else if let pin = c.pin { map.removeAnnotation(pin); c.pin = nil }
        if !live && (changed || newData), let first = points.first {
            var rect = MKMapRect(origin: MKMapPoint(first.coordinate), size: MKMapSize(width: 1, height: 1))
            for point in points { rect = rect.union(.init(origin: MKMapPoint(point.coordinate), size: .init(width: 1, height: 1))) }
            let pad = max(220, max(rect.width, rect.height) * 0.12)
            map.setVisibleMapRect(rect.insetBy(dx: -pad, dy: -pad), edgePadding: .init(top: 20, left: 12, bottom: 20, right: 12), animated: false)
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
            switch line.title {
            case "0": r.strokeColor = .systemTeal
            case "1": r.strokeColor = .systemOrange
            case "2": r.strokeColor = .systemPink
            default: r.strokeColor = .systemGray; r.lineDashPattern = [3, 5]
            }
            r.lineWidth = 4; r.lineCap = .round; r.lineJoin = .round
            return r
        }
    }
}

