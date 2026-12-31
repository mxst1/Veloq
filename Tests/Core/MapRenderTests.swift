import XCTest
@testable import VeloqCore

final class MapRenderTests: XCTestCase {
    private func point(_ index: Int, _ latitude: Double, _ longitude: Double,
                       segment: Int = 0, speed: Double? = 12, altitude: Double? = 300) -> TrackPoint {
        TrackPoint(time: Date(timeIntervalSince1970: 1_700_000_000 + Double(index)),
                   latitude: latitude, longitude: longitude, accuracy: 4, segment: segment,
                   speed: speed, source: speed == nil ? nil : .receiver, altitude: altitude,
                   course: 90, acceleration: nil, lateralG: nil, distance: 12, movingSeconds: 1)
    }

    func testAllCustomStylesUseOnlyVerifiedTileProviderAndLocalRouteSources() throws {
        let known = Set(["landuse", "landcover", "park", "water", "waterway", "building", "boundary",
                         "transportation", "place", "transportation_name"])
        for look in MapLook.allCases.filter(\.isCustom) {
            let doc = CustomMapStyle.document(look: look, network: true)
            XCTAssertEqual(doc["version"] as? Int, 8)
            let sources = try XCTUnwrap(doc["sources"] as? [String: [String: Any]])
            XCTAssertEqual(Set(sources.keys), Set([CustomMapStyle.tileSource, CustomMapStyle.archiveSource,
                                                  CustomMapStyle.tailSource, CustomMapStyle.markerSource]))
            XCTAssertEqual(sources[CustomMapStyle.tileSource]?["url"] as? String, CustomMapStyle.tileURL)
            XCTAssertEqual(doc["glyphs"] as? String, CustomMapStyle.glyphURL)
            XCTAssertTrue((sources[CustomMapStyle.tileSource]?["attribution"] as? String)?.contains("OpenStreetMap") == true)
            for id in [CustomMapStyle.archiveSource, CustomMapStyle.tailSource, CustomMapStyle.markerSource] {
                XCTAssertEqual(sources[id]?["type"] as? String, "geojson")
                XCTAssertNil(sources[id]?["url"])
                let collection = try XCTUnwrap(sources[id]?["data"] as? [String: Any])
                XCTAssertEqual(collection["type"] as? String, "FeatureCollection")
                XCTAssertEqual((collection["features"] as? [[String: Any]])?.count, 0)
            }
            let layers = try XCTUnwrap(doc["layers"] as? [[String: Any]])
            let ids = layers.compactMap { $0["id"] as? String }
            XCTAssertEqual(Set(ids).count, layers.count)
            for layer in layers where layer["source-layer"] != nil {
                XCTAssertTrue(known.contains(layer["source-layer"] as? String ?? ""))
                XCTAssertEqual(layer["source"] as? String, CustomMapStyle.tileSource)
            }
            for source in [CustomMapStyle.archiveSource, CustomMapStyle.tailSource] {
                for band in CustomMapStyle.routeBands {
                    XCTAssertTrue(ids.contains(CustomMapStyle.routeLayer(source, band, casing: true)))
                    XCTAssertTrue(ids.contains(CustomMapStyle.routeLayer(source, band, casing: false)))
                }
            }
            let json = try CustomMapStyle.json(look: look, network: true)
            XCTAssertFalse(json.contains("mapbox.com"))
            XCTAssertFalse(json.contains("demotiles"))
        }
    }

    func testIsolatedFixtureHasNoRemoteSourcesOrGlyphs() throws {
        for look in MapLook.allCases.filter(\.isCustom) {
            let json = try CustomMapStyle.json(look: look, network: false)
            XCTAssertFalse(json.contains("http"))
            let doc = CustomMapStyle.document(look: look, network: false)
            XCTAssertNil(doc["glyphs"])
            let sources = try XCTUnwrap(doc["sources"] as? [String: [String: Any]])
            XCTAssertEqual(sources.count, 3)
            XCTAssertNil(sources[CustomMapStyle.tileSource])
        }
        XCTAssertNotEqual(CustomMapPalette.forLook(.midnight).highway, CustomMapPalette.forLook(.mono).highway)
        XCTAssertNotEqual(CustomMapPalette.forLook(.pulse).background, CustomMapPalette.forLook(.midnight).background)
        XCTAssertEqual(CustomMapPalette.accent(.midnight, .mint), MapRouteAccent.mint.hex)
    }

    func testDatelineSplitDoesNotBridgePausedSegmentAndFitsLocally() throws {
        let points = [point(0, 10.0, 179.8), point(1, 10.1, -179.9),
                      point(2, 10.2, -179.8, segment: 1), point(3, 10.3, -179.7, segment: 1)]
        let collection = MapRouteGeometry.lineCollection(points, from: 1, through: 3, live: true, metric: .speed)
        let features = try XCTUnwrap(collection["features"] as? [[String: Any]])
        XCTAssertEqual(features.count, 3)
        let lines = try features.map {
            try XCTUnwrap(($0["geometry"] as? [String: Any])?["coordinates"] as? [[Double]])
        }
        XCTAssertEqual(lines[0].first!, [179.8, 10.0])
        XCTAssertEqual(lines[0].last?.first, 180)
        XCTAssertEqual(lines[1].first?.first, -180)
        XCTAssertEqual(lines[1].last!, [-179.9, 10.1])
        XCTAssertEqual(lines[2].first!, [-179.8, 10.2])
        XCTAssertTrue(lines.allSatisfy { line in
            zip(line, line.dropFirst()).allSatisfy { abs($0.0[0] - $0.1[0]) <= 180 }
        })
        let frame = try XCTUnwrap(MapViewport.fit(points, width: 360, height: 230))
        XCTAssertGreaterThan(abs(frame.longitude), 179)
        XCTAssertGreaterThan(frame.zoom, 7)
    }

    func testHistoryColorSemanticsAndIndependentMarker() throws {
        let points = [point(0, 42, -88, altitude: 99),
                      point(1, 42, -87.999, altitude: 300),
                      point(2, 42, -87.998, altitude: 500),
                      point(3, 42, -87.997, altitude: nil)]
        XCTAssertEqual(points.map { TraceColor.elevation.band($0) }, [0, 1, 2, -1])
        let history = MapRouteGeometry.lineCollection(points, from: 1, through: 3, live: false, metric: .elevation)
        let f = try XCTUnwrap(history["features"] as? [[String: Any]])
        XCTAssertEqual(f.compactMap { ($0["properties"] as? [String: Int])?["band"] }, [1, 2, -1])
        let markers = MapRouteGeometry.markers(points, live: false, selected: 2)
        let selected = try XCTUnwrap((markers["features"] as? [[String: Any]])?.last)
        XCTAssertEqual((selected["geometry"] as? [String: Any])?["coordinates"] as? [Double], [-87.998, 42])
        XCTAssertNil((selected["properties"] as? [String: Any])?["course"])
        let live = MapRouteGeometry.markers(points, live: true, selected: nil)
        let head = try XCTUnwrap((live["features"] as? [[String: Any]])?.last)
        XCTAssertEqual((head["properties"] as? [String: Any])?["course"] as? Double, 90)
    }

    func testChunkBoundaryAndFramingDistance() throws {
        let points = (0..<130).map { point($0, 40, -90 + Double($0) * 0.0001) }
        let archive = MapRouteGeometry.lineCollection(points, from: 1, through: 128, live: true, metric: .speed)
        let tail = MapRouteGeometry.lineCollection(points, from: 129, through: 129, live: true, metric: .speed)
        func coords(_ collection: [String: Any]) throws -> [[Double]] {
            let f = try XCTUnwrap((collection["features"] as? [[String: Any]])?.last)
            return try XCTUnwrap((f["geometry"] as? [String: Any])?["coordinates"] as? [[Double]])
        }
        XCTAssertEqual(try coords(archive).last, try coords(tail).first)
        let close = MapViewport.follow(points[0], distance: .close, height: 215)
        let normal = MapViewport.follow(points[0], distance: .normal, height: 215)
        let wide = MapViewport.follow(points[0], distance: .wide, height: 215)
        XCTAssertGreaterThan(close.zoom, normal.zoom)
        XCTAssertGreaterThan(normal.zoom, wide.zoom)
        XCTAssertFalse(MapRouteGeometry.supports(point(0, 89, 0)))
    }
}

