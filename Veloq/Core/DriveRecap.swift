import Foundation

/// All disclosure options are intentionally per share, never persistent.
struct DriveShareOptions: Equatable, Hashable {
    var date = false
    var route = false
    var vehicle = false
}

/// A limited, display-only snapshot for the share card. It never stores the
/// original Drive, title, notes, precise coordinate, timestamp, ID or speed.
/// The resulting image contains only what the user previewed.
struct DriveSharePayload: Equatable {
    struct Vertex: Equatable {
        let x: Double
        let y: Double
    }
    let distance: Double?
    let seconds: Double?
    let ascent: Double?
    let day: Date?
    let vehicle: String?
    let route: [[Vertex]]

    init(drive: Drive, points: [TrackPoint], options: DriveShareOptions,
         calendar: Calendar = .current) {
        func measured(_ value: Double) -> Double? {
            value.isFinite && value >= 0 ? value : nil
        }
        distance = measured(drive.distance)
        // The duration formatter uses integer seconds.
        seconds = measured(drive.seconds).flatMap { $0 < Double(Int.max / 2) ? $0 : nil }
        ascent = Self.hasElevation(points) ? measured(drive.climb) : nil
        day = options.date ? calendar.startOfDay(for: drive.started) : nil
        let name = drive.vehicleName.trimmingCharacters(in: .whitespacesAndNewlines)
        vehicle = options.vehicle && !name.isEmpty ? String(name.prefix(64)) : nil
        route = options.route ? Self.routeShape(points) : []
    }

    static func hasElevation(_ points: [TrackPoint]) -> Bool {
        points.lazy.filter { $0.altitude?.isFinite == true }.prefix(2).count >= 2
    }

    /// Relative, north-up route silhouette, no map tiles or scale metadata.
    /// Relative patterns may still be identifiable; callers must obtain
    /// explicit per-image permission and display that warning.
    static func routeShape(_ points: [TrackPoint]) -> [[Vertex]] {
        var paths: [[Vertex]] = [], run: [Vertex] = []
        var anchor: TrackPoint?, previous: TrackPoint?, longitude = 0.0
        func flush() {
            if run.count > 1 { paths.append(run) }
            run.removeAll(keepingCapacity: true)
        }
        for point in points {
            guard point.latitude.isFinite, point.longitude.isFinite,
                  abs(point.latitude) <= 90, abs(point.longitude) <= 180 else {
                flush(); previous = nil; continue
            }
            if anchor == nil { anchor = point }
            guard let anchor else { continue }
            if previous?.segment != point.segment { flush() }
            if let previous {
                let delta = point.longitude - previous.longitude
                longitude += delta > 180 ? delta - 360 : delta < -180 ? delta + 360 : delta
            } else {
                let delta = point.longitude - anchor.longitude
                longitude = delta > 180 ? delta - 360 : delta < -180 ? delta + 360 : delta
            }
            let vertex = Vertex(x: longitude * max(0.01, cos(anchor.latitude * .pi / 180)),
                                y: anchor.latitude - point.latitude)
            if run.last != vertex { run.append(vertex) }
            previous = point
        }
        flush()
        let vertices = paths.flatMap { $0 }
        guard let minX = vertices.map(\.x).min(), let maxX = vertices.map(\.x).max(),
              let minY = vertices.map(\.y).min(), let maxY = vertices.map(\.y).max() else { return [] }
        let span = max(maxX - minX, maxY - minY)
        guard span.isFinite, span > 0.0000001 else { return [] }
        let centerX = (minX + maxX) / 2, centerY = (minY + maxY) / 2
        let step = max(1, Int(ceil(Double(vertices.count) / 1_600)))
        return paths.map { path in
            path.enumerated().compactMap { index, vertex in
                guard index.isMultiple(of: step) || index == path.count - 1 else { return nil }
                return Vertex(x: min(1, max(0, 0.5 + (vertex.x - centerX) / span)),
                              y: min(1, max(0, 0.5 + (vertex.y - centerY) / span)))
            }
        }
    }
}
