import CoreLocation
import FlightCore
import Foundation

/// Coarse world data that ships with the app.
struct WorldData: Sendable {
    struct Country: Identifiable, Sendable {
        let id: String
        let rings: [[Coordinate]]
        var name: String { Locale.current.localizedString(forRegionCode: id) ?? id }
        /// Terrain tiles that cover the country.
        var tiles: [TileID] { Terrain.tiles(covering: rings) }
        func contains(_ c: Coordinate) -> Bool { rings.contains { Polygon.contains(c, ring: $0) } }
    }

    static let folder = Bundle.main.resourceURL!.appendingPathComponent("World", isDirectory: true)

    var waypoints: [Waypoint] = []
    var countries: [Country] = []
    /// Lines of the bundled runway list by airport. They are read when an airport is opened.
    var runwayLines: [Substring: [Substring]] = [:]
    var zones = AirportZones()
    /// GeoJSON of the bundled airports, used where no detailed data is downloaded.
    var airportShapes = Data()

    static func load() -> WorldData {
        func text(_ name: String) -> String { (try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)) ?? "" }
        var world = WorldData()
        let airports = text("airports.tsv")
        world.waypoints = NavIndex.world(airports: airports, navaids: text("navaids.tsv"))
        world.countries = countries()
        world.zones = AirportZones(text("zones.tsv"))
        world.runwayLines = Dictionary(grouping: text("runways.tsv").split(separator: "\n")) { $0.prefix { $0 != "\t" } }
        return world
    }

    /// Bundled airports outside the countries with detailed data.
    static func airportFeatures(excluding countries: Set<String>) -> Data {
        guard let source = try? String(contentsOf: folder.appendingPathComponent("airports.tsv"), encoding: .utf8) else { return Data() }
        let features: [[String: Any]] = source.split(separator: "\n").compactMap { line in
            let f = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard f.count >= 7, !countries.contains(String(f[5])), let lat = Double(f[2]), let lon = Double(f[3]) else { return nil }
            return GeoJSON.point(Coordinate(lat, lon), ["label": String(f[0]), "size": String(f[6])])
        }
        return GeoJSON.collection(features)
    }

    private static func countries() -> [Country] {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("countries.geojson")),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let features = root["features"] as? [[String: Any]] else { return [] }
        return features.compactMap { f in
            guard let p = f["properties"] as? [String: Any], let iso = p["iso"] as? String, iso.count == 2,
                  let g = f["geometry"] as? [String: Any] else { return nil }
            let polygons: [[[[Double]]]]
            if let many = g["coordinates"] as? [[[[Double]]]] { polygons = many }
            else if let one = g["coordinates"] as? [[[Double]]] { polygons = [one] } else { return nil }
            let rings = polygons.compactMap { $0.first?.compactMap { $0.count >= 2 ? Coordinate($0[1], $0[0]) : nil } }
            return Country(id: iso, rings: rings)
        }
    }
}

enum GeoJSON {
    static func position(_ c: Coordinate) -> [Double] { [c.longitude, c.latitude] }
    static func feature(_ type: String, _ coordinates: Any, _ properties: [String: Any]) -> [String: Any] {
        ["type": "Feature", "properties": properties, "geometry": ["type": type, "coordinates": coordinates]]
    }
    static func point(_ c: Coordinate, _ p: [String: Any] = [:]) -> [String: Any] { feature("Point", position(c), p) }
    static func line(_ c: [Coordinate], _ p: [String: Any] = [:]) -> [String: Any] { feature("LineString", c.map(position), p) }
    static func collection(_ features: [[String: Any]]) -> Data {
        (try? JSONSerialization.data(withJSONObject: ["type": "FeatureCollection", "features": features])) ?? Data()
    }
}
