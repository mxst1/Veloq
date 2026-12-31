import Foundation

/// History measurement bands are unchanged across map providers.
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
    func band(_ p: TrackPoint) -> Int {
        guard let value = value(p), value.isFinite else { return -1 }
        let cuts: [Double]
        switch self {
        case .speed: cuts = [5, 15]
        case .elevation: cuts = [100, 500]
        case .acceleration: cuts = [-0.5, 0.5]
        case .braking: cuts = [0.3, 1.5]
        }
        return value < cuts[0] ? 0 : value < cuts[1] ? 1 : 2
    }
}

struct CustomMapPalette {
    let background, residential, park, forest, water, building: String
    let minor, collector, major, highway, roadCasing, label, secondaryLabel: String
    let route: UInt32
    static func forLook(_ look: MapLook) -> CustomMapPalette {
        switch look {
        case .mono:
            return .init(background: "#151515", residential: "#191919", park: "#1C1C1C",
                         forest: "#202020", water: "#292929", building: "#222222",
                         minor: "#414141", collector: "#686868", major: "#969696", highway: "#CCCCCC",
                         roadCasing: "#262626", label: "#D1D1D1", secondaryLabel: "#A7A7A7", route: 0xFF5057)
        case .pulse:
            return .init(background: "#18172B", residential: "#211C36", park: "#202D38",
                         forest: "#243039", water: "#111E35", building: "#302745",
                         minor: "#4F4068", collector: "#695783", major: "#8771A9", highway: "#B19CD9",
                         roadCasing: "#2D253F", label: "#E0D5F5", secondaryLabel: "#B0A3C8", route: 0x51D5EC)
        default:
            return .init(background: "#171B22", residential: "#1D2229", park: "#192B29",
                         forest: "#1E302F", water: "#0C202D", building: "#272D35",
                         minor: "#414953", collector: "#676970", major: "#837473", highway: "#B6624C",
                         roadCasing: "#30353E", label: "#E0E3E8", secondaryLabel: "#A5ACB7", route: 0xFF783B)
        }
    }
    static func accent(_ look: MapLook, _ choice: MapRouteAccent?) -> UInt32 {
        choice?.hex ?? (look.isCustom ? forLook(look).route : 0xFF375F)
    }
    static func css(_ rgb: UInt32) -> String { String(format: "#%06X", rgb & 0xFFFFFF) }
}

enum CustomMapStyle {
    static let tileURL = "https://tiles.openfreemap.org/planet"
    static let glyphURL = "https://tiles.openfreemap.org/fonts/{fontstack}/{range}.pbf"
    static let tileSource = "openmaptiles"
    static let archiveSource = "veloq-route-archive"
    static let tailSource = "veloq-route-tail"
    static let markerSource = "veloq-route-markers"
    static let markerImage = "veloq-heading-marker"
    static let attribution = "<a href=\"https://openfreemap.org\">OpenFreeMap</a> <a href=\"https://www.openmaptiles.org/\">&copy; OpenMapTiles</a> Data from <a href=\"https://www.openstreetmap.org/copyright\">OpenStreetMap</a>"
    static let bandColors: [Int: UInt32] = [-1: 0xA0A0A6, 0: 0x30D5B5, 1: 0xFF9F43, 2: 0xFF427F]
    static let routeBands = [-1, 0, 1, 2, 3]
    static func routeLayer(_ source: String, _ band: Int, casing: Bool) -> String {
        "\(source)-\(band)-\(casing ? "casing" : "line")"
    }
    static func emptyCollection() -> [String: Any] { ["type": "FeatureCollection", "features": [[String: Any]]()] }

    private static func zoom(_ stops: [(Double, Double)]) -> [Any] {
        var expression: [Any] = ["interpolate", ["linear"], ["zoom"]]
        for (z, value) in stops { expression.append(z); expression.append(value) }
        return expression
    }
    private static func member(_ key: String, _ classes: [String]) -> [Any] {
        ["match", ["get", key], classes, true, false]
    }
    private static func layer(_ id: String, _ type: String, sourceLayer: String? = nil,
                              paint: [String: Any], layout: [String: Any]? = nil,
                              filter: [Any]? = nil, minzoom: Double? = nil) -> [String: Any] {
        var result: [String: Any] = ["id": id, "type": type, "paint": paint]
        if let sourceLayer { result["source"] = tileSource; result["source-layer"] = sourceLayer }
        if let layout { result["layout"] = layout }
        if let filter { result["filter"] = filter }
        if let minzoom { result["minzoom"] = minzoom }
        return result
    }
    /// Only the vector-tile and glyph endpoints below are remote. Every route
    /// marker source is an empty in-memory GeoJSON collection at style load.
    static func document(look: MapLook, network: Bool) -> [String: Any] {
        let p = CustomMapPalette.forLook(look)
        var sources: [String: Any] = [:]
        var layers: [[String: Any]] = [layer("background", "background", paint: ["background-color": p.background])]
        if network {
            sources[tileSource] = ["type": "vector", "url": tileURL, "attribution": attribution]
            layers.append(layer("residential", "fill", sourceLayer: "landuse",
                                paint: ["fill-color": p.residential], filter: member("class", ["residential", "commercial", "industrial", "retail"])))
            layers.append(layer("landcover-green", "fill", sourceLayer: "landcover",
                                paint: ["fill-color": p.forest, "fill-opacity": 0.9],
                                filter: member("class", ["wood", "grass", "farmland", "wetland"])))
            layers.append(layer("parks", "fill", sourceLayer: "park", paint: ["fill-color": p.park, "fill-opacity": 0.94]))
            layers.append(layer("water", "fill", sourceLayer: "water", paint: ["fill-color": p.water]))
            layers.append(layer("waterways", "line", sourceLayer: "waterway",
                                paint: ["line-color": p.water, "line-width": zoom([(8, 0.5), (14, 2.0), (19, 9.0)])],
                                layout: ["line-cap": "round", "line-join": "round"]))
            // Subtle building footprints, no fabricated terrain or objects.
            layers.append(layer("buildings", "fill", sourceLayer: "building",
                                paint: ["fill-color": p.building, "fill-outline-color": p.residential, "fill-opacity": look == .mono ? 0.55 : 0.95],
                                minzoom: 13.0))
            layers.append(layer("administrative-boundary", "line", sourceLayer: "boundary",
                                paint: ["line-color": p.secondaryLabel, "line-width": 0.65, "line-opacity": 0.28, "line-dasharray": [2, 2]],
                                filter: ["all", ["<=", ["get", "admin_level"], 4], ["!=", ["get", "maritime"], 1]]))

            let roadLayout: [String: Any] = ["line-cap": "round", "line-join": "round"]
            let lineGeometry = member("class", ["motorway", "trunk", "primary", "secondary", "tertiary", "minor", "service", "track", "path"])
            let notTunnel: [Any] = ["!=", ["get", "brunnel"], "tunnel"]
            let isLine: [Any] = ["match", ["geometry-type"], ["LineString", "MultiLineString"], true, false]
            layers.append(layer("tunnel", "line", sourceLayer: "transportation",
                                paint: ["line-color": p.collector, "line-opacity": 0.55, "line-dasharray": [1.5, 1.5], "line-width": zoom([(8, 0.5), (14, 1.6), (19, 6)])],
                                layout: roadLayout, filter: ["all", isLine, lineGeometry, ["==", ["get", "brunnel"], "tunnel"]]))
            let roadTiers: [(String, [String], String, Double, [(Double, Double)])] = [
                ("minor", ["minor", "service", "track", "path"], p.minor, 11.5, [(12, 0.4), (14, 1.5), (16, 2.5), (20, 10)]),
                ("collector", ["secondary", "tertiary"], p.collector, 7.5, [(8, 0.5), (12, 1.3), (16, 3.5), (20, 14)]),
                ("major", ["trunk", "primary"], p.major, 5.0, [(5, 0.5), (10, 1.0), (14, 2.5), (17, 5), (20, 16)]),
                ("highway", ["motorway"], p.highway, 4.5, [(5, 0.65), (10, 1.5), (14, 3.8), (17, 7.0), (20, 19)])
            ]
            for (name, classes, color, minimum, stops) in roadTiers {
                let filter: [Any] = ["all", isLine, notTunnel, member("class", classes)]
                layers.append(layer("road-\(name)-casing", "line", sourceLayer: "transportation",
                                    paint: ["line-color": p.roadCasing, "line-width": zoom(stops.map { ($0.0, $0.1 + 1.25) })],
                                    layout: roadLayout, filter: filter, minzoom: minimum))
                layers.append(layer("road-\(name)", "line", sourceLayer: "transportation",
                                    paint: ["line-color": color, "line-width": zoom(stops)],
                                    layout: roadLayout, filter: filter, minzoom: minimum))
            }
            let name: [Any] = ["coalesce", ["get", "name:en"], ["get", "name_en"], ["get", "name"]]
            let placeLayout: [String: Any] = ["text-field": name, "text-font": ["Noto Sans Regular"],
                                               "text-size": zoom([(4, 10), (10, 12), (15, 14)]), "text-padding": 4]
            layers.append(layer("major-place-names", "symbol", sourceLayer: "place",
                                paint: ["text-color": p.label, "text-halo-color": p.background, "text-halo-width": 1.1],
                                layout: placeLayout, filter: member("class", ["city", "town", "country", "state"]), minzoom: 4))
            layers.append(layer("district-names", "symbol", sourceLayer: "place",
                                paint: ["text-color": p.secondaryLabel, "text-halo-color": p.background, "text-halo-width": 1.1],
                                layout: ["text-field": name, "text-font": ["Noto Sans Regular"], "text-size": 11.5, "text-padding": 7],
                                filter: member("class", ["village", "suburb", "borough", "quarter", "neighbourhood", "hamlet"]), minzoom: 10))
            let majorRef: [Any] = ["coalesce", ["get", "ref"], name]
            layers.append(layer("major-road-names", "symbol", sourceLayer: "transportation_name",
                                paint: ["text-color": p.label, "text-halo-color": p.background, "text-halo-width": 1.3],
                                layout: ["symbol-placement": "line", "text-field": majorRef, "text-font": ["Noto Sans Regular"],
                                         "text-size": 11, "text-padding": 6, "symbol-spacing": 280],
                                filter: member("class", ["motorway", "trunk", "primary", "secondary"]), minzoom: 11.0))
            layers.append(layer("local-road-names", "symbol", sourceLayer: "transportation_name",
                                paint: ["text-color": p.secondaryLabel, "text-halo-color": p.background, "text-halo-width": 1.1],
                                layout: ["symbol-placement": "line", "text-field": name, "text-font": ["Noto Sans Regular"],
                                         "text-size": 10.5, "text-padding": 5, "symbol-spacing": 250],
                                filter: member("class", ["tertiary", "minor", "service"]), minzoom: 14.2))
        }

        // These overlays are not an online data source. The renderer assigns
        // local features in memory as the user records or scrubs their trip.
        for source in [archiveSource, tailSource, markerSource] {
            sources[source] = ["type": "geojson", "data": emptyCollection()]
        }
        for source in [archiveSource, tailSource] {
            for band in routeBands {
                let filter: [Any] = ["==", ["get", "band"], band]
                let color = CustomMapPalette.css(band == 3 ? p.route : bandColors[band]!)
                for casing in [true, false] {
                    var paint: [String: Any] = ["line-color": casing ? "#14161D" : color, "line-width": casing ? 7.0 : 4.5]
                    if band == -1 { paint["line-dasharray"] = [1.2, 1.5] }
                    layers.append(["id": routeLayer(source, band, casing: casing), "type": "line", "source": source,
                                   "filter": filter, "layout": ["line-cap": "round", "line-join": "round"], "paint": paint])
                }
            }
        }
        layers.append(["id": "veloq-start-dot", "type": "circle", "source": markerSource,
                       "filter": ["==", ["get", "kind"], "start"],
                       "paint": ["circle-radius": 4, "circle-color": CustomMapPalette.css(p.route), "circle-stroke-width": 1.6, "circle-stroke-color": "#FFFFFF"]])
        layers.append(["id": "veloq-marker-dot", "type": "circle", "source": markerSource,
                       "filter": ["all", ["!=", ["get", "kind"], "start"], ["!", ["has", "course"]]],
                       "paint": ["circle-radius": 7, "circle-color": CustomMapPalette.css(p.route), "circle-stroke-width": 2, "circle-stroke-color": "#FFFFFF"]])
        layers.append(["id": "veloq-heading", "type": "symbol", "source": markerSource,
                       "filter": ["has", "course"],
                       "layout": ["icon-image": markerImage, "icon-size": 1, "icon-rotate": ["get", "course"],
                                  "icon-rotation-alignment": "map", "icon-allow-overlap": true, "icon-ignore-placement": true]])

        var style: [String: Any] = ["version": 8, "name": "Veloq " + look.rawValue,
                                    "sources": sources, "layers": layers]
        if network { style["glyphs"] = glyphURL }
        return style
    }

    static func json(look: MapLook, network: Bool) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: document(look: look, network: network), options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }
}



/// Geometry for the SDK is in-memory GeoJSON (longitude, latitude). Building
/// it separately lets the core tests verify that pauses and the dateline do
/// not produce false roads, and that no coordinates are sent as a URL.
enum MapRouteGeometry {
    static let limitLatitude = 85.05112878
    static func supports(_ point: TrackPoint) -> Bool {
        point.latitude.isFinite && abs(point.latitude) <= limitLatitude &&
        point.longitude.isFinite && abs(point.longitude) <= 180
    }
    private static func coordinate(_ p: TrackPoint) -> [Double] { [p.longitude, p.latitude] }

    static func lineCollection(_ points: [TrackPoint], from: Int, through: Int,
                               live: Bool, metric: TraceColor) -> [String: Any] {
        let low = max(1, from), high = min(through, points.count - 1)
        guard low <= high else { return CustomMapStyle.emptyCollection() }
        var features: [[String: Any]] = []
        var coords: [[Double]] = []
        var currentBand: Int?
        func flush() {
            if coords.count >= 2, let band = currentBand {
                features.append(["type": "Feature", "properties": ["band": band],
                                 "geometry": ["type": "LineString", "coordinates": coords]])
            }
            coords = []
        }
        for i in low...high {
            let a = points[i - 1], b = points[i]
            guard a.segment == b.segment, supports(a), supports(b) else {
                flush(); currentBand = nil; continue
            }
            let band = live ? 3 : metric.band(b)
            if currentBand != band {
                flush(); currentBand = band
            }
            if coords.isEmpty { coords = [coordinate(a)] }

            // Split wrapped segments at +180/-180, not a line spanning the
            // entire world. The interpolated seam belongs to this real edge.
            let delta = b.longitude - a.longitude
            if abs(delta) > 180 {
                let adjusted = b.longitude + (delta > 0 ? -360 : 360)
                let denominator = adjusted - a.longitude
                let seam = delta > 0 ? -180.0 : 180.0
                if abs(denominator) < 1e-10 {
                    coords.append([seam, b.latitude])
                    flush()
                    coords = [[-seam, b.latitude]]
                } else {
                    let fraction = (seam - a.longitude) / denominator
                    let latitude = a.latitude + fraction * (b.latitude - a.latitude)
                    coords.append([seam, latitude]); flush()
                    coords = [[-seam, latitude], coordinate(b)]
                }
            } else { coords.append(coordinate(b)) }
        }
        flush()
        return ["type": "FeatureCollection", "features": features]
    }

    static func markers(_ points: [TrackPoint], live: Bool, selected: Int?) -> [String: Any] {
        guard let index = selected ?? (live && !points.isEmpty ? points.count - 1 : nil),
              points.indices.contains(index), supports(points[index]) else { return CustomMapStyle.emptyCollection() }
        func feature(_ p: TrackPoint, _ kind: String, direction: Bool = false) -> [String: Any] {
            var properties: [String: Any] = ["kind": kind]
            if direction, let course = p.course, course.isFinite, (0..<360).contains(course) { properties["course"] = course }
            return ["type": "Feature", "properties": properties,
                    "geometry": ["type": "Point", "coordinates": coordinate(p)]]
        }
        var features: [[String: Any]] = []
        if index > 0, let first = points.first, supports(first) { features.append(feature(first, "start")) }
        features.append(feature(points[index], live ? "head" : "selected", direction: live))
        return ["type": "FeatureCollection", "features": features]
    }
}

/// Web Mercator framing without crossing the long way around the antimeridian.
struct MapViewport {
    var latitude: Double
    var longitude: Double
    var zoom: Double
    private static func normalized(_ lon: Double) -> Double {
        let wrapped = (lon + 180).truncatingRemainder(dividingBy: 360)
        return (wrapped < 0 ? wrapped + 360 : wrapped) - 180
    }
    private static func mercator(_ lat: Double) -> Double {
        log(tan(.pi / 4 + lat * .pi / 360)) / (2 * .pi)
    }
    static func fit(_ points: [TrackPoint], width: Double, height: Double) -> MapViewport? {
        let valid = points.filter(MapRouteGeometry.supports)
        guard !valid.isEmpty else { return nil }
        let longitudes = valid.map { ($0.longitude + 360).truncatingRemainder(dividingBy: 360) }.sorted()
        var largestGap = -1.0, gapEnd = longitudes[0]
        for i in longitudes.indices {
            let next = i + 1 == longitudes.count ? longitudes[0] + 360 : longitudes[i + 1]
            let gap = next - longitudes[i]
            if gap > largestGap { largestGap = gap; gapEnd = next }
        }
        let spanX = max(0, 360 - largestGap) / 360
        let ys = valid.map { mercator($0.latitude) }
        let yLow = ys.min()!, yHigh = ys.max()!
        let spanY = max(0, yHigh - yLow)
        let centerY = (yLow + yHigh) / 2
        let centerLat = (2 * atan(exp(centerY * 2 * .pi)) - .pi / 2) * 180 / .pi
        let zx = log2(max(48, width - 64) / (512 * max(0.0000001, spanX)))
        let zy = log2(max(48, height - 64) / (512 * max(0.0000001, spanY)))
        return .init(latitude: centerLat, longitude: normalized(gapEnd + (360 - largestGap) / 2),
                     zoom: max(1, min(17, zx, zy)))
    }

    static func follow(_ point: TrackPoint, distance: MapFollowDistance, height: Double) -> MapViewport {
        // Flat camera's approximate field height; close/standard/wide are
        // camera distances, not a claim about physical road scale.
        let metersPerPixel = distance.meters * 0.85 / max(120, height)
        let earthAtLatitude = 40_075_016.686 * cos(point.latitude * .pi / 180)
        let zoom = log2(max(1, earthAtLatitude) / (512 * metersPerPixel))
        return .init(latitude: point.latitude, longitude: point.longitude, zoom: max(2, min(19, zoom)))
    }
}

