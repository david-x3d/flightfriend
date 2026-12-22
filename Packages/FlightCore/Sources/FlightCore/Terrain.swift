import Foundation

public struct TileID: Hashable, Codable, Sendable {
    public let z, x, y: Int
    public init(z: Int, x: Int, y: Int) { self.z = z; self.x = x; self.y = y }

    public var bounds: BoundingBox {
        let n = pow(2, Double(z))
        func lat(_ y: Double) -> Double { atan(sinh(.pi * (1 - 2 * y / n))) * 180 / .pi }
        return BoundingBox(south: lat(Double(y + 1)), west: Double(x) / n * 360 - 180, north: lat(Double(y)), east: Double(x + 1) / n * 360 - 180)
    }
}

/// Web Mercator elevation tiles, 256 x 256, heights in meters.
public enum Terrain {
    /// About 100 m per sample in central Europe.
    public static let zoom = 10

    public static func url(_ t: TileID) -> URL {
        URL(string: "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/\(t.z)/\(t.x)/\(t.y).png")!
    }

    /// Fractional tile coordinates.
    public static func position(_ c: Coordinate, zoom: Int = zoom) -> (x: Double, y: Double) {
        let n = pow(2, Double(zoom)), lat = min(max(c.latitude, -85.05), 85.05) * .pi / 180
        return ((c.longitude + 180) / 360 * n, (1 - asinh(tan(lat)) / .pi) / 2 * n)
    }

    public static func tile(at c: Coordinate, zoom: Int = zoom) -> TileID {
        let p = position(c, zoom: zoom), last = (1 << zoom) - 1
        return TileID(z: zoom, x: min(max(0, Int(p.x)), last), y: min(max(0, Int(p.y)), last))
    }

    public static func tiles(in box: BoundingBox, zoom: Int = zoom) -> [TileID] {
        let a = tile(at: Coordinate(box.north, box.west), zoom: zoom), b = tile(at: Coordinate(box.south, box.east), zoom: zoom)
        guard a.x <= b.x, a.y <= b.y else { return [] }
        return (a.y...b.y).flatMap { y in (a.x...b.x).map { TileID(z: zoom, x: $0, y: y) } }
    }

    /// Tiles within a distance of a route.
    public static func tiles(along route: [Coordinate], radiusNM: Double) -> [TileID] {
        var seen = Set<TileID>()
        let points = route.count < 2 ? route : zip(route, route.dropFirst()).flatMap { Geo.path($0, $1, stepNM: 5) }
        return points.flatMap { tiles(in: BoundingBox(around: $0, radiusNM: radiusNM)) }.filter { seen.insert($0).inserted }
    }

    /// Tiles that touch a country outline. Rings are outer boundaries.
    public static func tiles(covering rings: [[Coordinate]], zoom: Int = zoom) -> [TileID] {
        var out = Set<TileID>()
        for ring in rings {
            guard let box = BoundingBox(ring) else { continue }
            for (a, b) in zip(ring, ring.dropFirst()) {
                let p = position(a, zoom: zoom), q = position(b, zoom: zoom)
                let steps = max(1, Int(max(abs(p.x - q.x), abs(p.y - q.y)) * 4))
                for s in 0...steps {
                    let f = Double(s) / Double(steps)
                    out.insert(TileID(z: zoom, x: Int(p.x + (q.x - p.x) * f), y: Int(p.y + (q.y - p.y) * f)))
                }
            }
            for t in tiles(in: box, zoom: zoom) where !out.contains(t) {
                let b = t.bounds
                if Polygon.contains(Coordinate((b.south + b.north) / 2, (b.west + b.east) / 2), ring: ring) { out.insert(t) }
            }
        }
        return Array(out)
    }

    /// Terrarium encoding: meters = R * 256 + G + B / 256 - 32768.
    public static func decode(rgba: [UInt8]) -> [Float]? {
        guard rgba.count == 256 * 256 * 4 else { return nil }
        return (0..<65536).map { (i: Int) -> Float in
            let red = Float(rgba[i * 4]), green = Float(rgba[i * 4 + 1]), blue = Float(rgba[i * 4 + 2])
            return red * 256 + green + blue / 256 - 32768
        }
    }
}

public enum TerrainAlert: Int, Comparable, Sendable {
    case none, caution, warning
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    /// Looks along the current track and vertical path. `ground` returns feet, nil where data is missing.
    public static func evaluate(fix: Fix, verticalSpeed: Double, airports: [Coordinate],
                                ground: (Coordinate) -> Double?) -> TerrainAlert {
        guard let gs = fix.groundSpeed, let track = fix.track, gs > 40, fix.verticalAccuracyM >= 0 else { return .none }
        // Every landing would trigger it otherwise.
        guard !airports.contains(where: { Geo.distance($0, fix.coordinate) < 2.5 }) else { return .none }
        var result = TerrainAlert.none
        for second in stride(from: 0.0, through: 120, by: 5) {
            let c = Geo.destination(fix.coordinate, bearing: track, distance: gs * second / 3600)
            guard let terrain = ground(c) else { continue }
            let clearance = fix.altitudeFt + verticalSpeed * second / 60 - terrain
            if clearance < 200 && second <= 60 { return .warning }
            if clearance < 400 { result = .caution }
        }
        return result
    }
}
