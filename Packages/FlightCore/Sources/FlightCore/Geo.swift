import Foundation

public struct Coordinate: Codable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(_ latitude: Double, _ longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    public var isValid: Bool {
        latitude.isFinite && longitude.isFinite && abs(latitude) <= 90 && abs(longitude) <= 180
    }
}

/// Great-circle navigation on a sphere. Distances are nautical miles, angles are degrees true.
public enum Geo {
    public static let earthRadiusNM = 3440.065
    static let rad = Double.pi / 180

    public static func normalize(_ degrees: Double) -> Double {
        let r = degrees.truncatingRemainder(dividingBy: 360)
        return r < 0 ? r + 360 : r
    }

    /// Signed difference `a - b` in -180...180.
    public static func difference(_ a: Double, _ b: Double) -> Double {
        let d = normalize(a - b)
        return d > 180 ? d - 360 : d
    }

    public static func distance(_ a: Coordinate, _ b: Coordinate) -> Double {
        let dLat = (b.latitude - a.latitude) * rad, dLon = (b.longitude - a.longitude) * rad
        let h = pow(sin(dLat / 2), 2) + cos(a.latitude * rad) * cos(b.latitude * rad) * pow(sin(dLon / 2), 2)
        return 2 * earthRadiusNM * asin(min(1, h.squareRoot()))
    }

    public static func bearing(_ a: Coordinate, _ b: Coordinate) -> Double {
        let p1 = a.latitude * rad, p2 = b.latitude * rad, dLon = (b.longitude - a.longitude) * rad
        return normalize(atan2(sin(dLon) * cos(p2), cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dLon)) / rad)
    }

    public static func destination(_ from: Coordinate, bearing: Double, distance: Double) -> Coordinate {
        let d = distance / earthRadiusNM, p = from.latitude * rad, b = bearing * rad
        let lat = asin(sin(p) * cos(d) + cos(p) * sin(d) * cos(b))
        let lon = from.longitude * rad + atan2(sin(b) * sin(d) * cos(p), cos(d) - sin(p) * sin(lat))
        let wrapped = normalize(lon / rad + 180) - 180
        return Coordinate(lat / rad, wrapped)
    }

    /// Cross-track (positive right of course) and along-track distance from `start`.
    public static func trackOffset(_ p: Coordinate, from start: Coordinate, to end: Coordinate) -> (cross: Double, along: Double) {
        let d = distance(start, p) / earthRadiusNM
        let angle = (bearing(start, p) - bearing(start, end)) * rad
        let cross = asin(max(-1, min(1, sin(d) * sin(angle))))
        let ratio = max(-1, min(1, cos(d) / cos(cross)))
        let along = acos(ratio) * (cos(angle) < 0 ? -1 : 1)
        return (cross * earthRadiusNM, along * earthRadiusNM)
    }

    /// The point of the leg that is closest to `p`.
    static func nearest(to p: Coordinate, from a: Coordinate, to b: Coordinate) -> Coordinate {
        let along = trackOffset(p, from: a, to: b).along
        return along <= 0 ? a : along >= distance(a, b) ? b : destination(a, bearing: bearing(a, b), distance: along)
    }

    /// Points along a great circle, close enough together to draw as straight segments.
    public static func path(_ a: Coordinate, _ b: Coordinate, stepNM: Double = 20) -> [Coordinate] {
        let total = distance(a, b), steps = max(1, Int((total / stepNM).rounded(.up)))
        guard steps > 1 else { return [a, b] }
        var points = [a]
        for i in 1..<steps {
            let from = points[i - 1], left = total * Double(steps - i + 1) / Double(steps)
            points.append(destination(from, bearing: bearing(from, b), distance: left / Double(steps - i + 1)))
        }
        return points + [b]
    }
}

public struct BoundingBox: Codable, Hashable, Sendable {
    public var south, west, north, east: Double

    public init(south: Double, west: Double, north: Double, east: Double) {
        self.south = south; self.west = west; self.north = north; self.east = east
    }

    public init?(_ points: [Coordinate]) {
        guard let first = points.first else { return nil }
        self.init(south: first.latitude, west: first.longitude, north: first.latitude, east: first.longitude)
        for p in points {
            south = min(south, p.latitude); north = max(north, p.latitude)
            west = min(west, p.longitude); east = max(east, p.longitude)
        }
    }

    public init(around c: Coordinate, radiusNM: Double) {
        let lat = radiusNM / 60, lon = radiusNM / 60 / max(0.05, cos(c.latitude * .pi / 180))
        self.init(south: c.latitude - lat, west: c.longitude - lon, north: c.latitude + lat, east: c.longitude + lon)
    }

    public func contains(_ c: Coordinate) -> Bool {
        c.latitude >= south && c.latitude <= north && c.longitude >= west && c.longitude <= east
    }

    public func intersects(_ o: BoundingBox) -> Bool {
        o.south <= north && o.north >= south && o.west <= east && o.east >= west
    }
}

public enum Polygon {
    public static func contains(_ c: Coordinate, ring: [Coordinate]) -> Bool {
        var inside = false
        var j = ring.count - 1
        for i in ring.indices {
            let a = ring[i], b = ring[j]
            if (a.latitude > c.latitude) != (b.latitude > c.latitude),
               c.longitude < (b.longitude - a.longitude) * (c.latitude - a.latitude) / (b.latitude - a.latitude) + a.longitude {
                inside.toggle()
            }
            j = i
        }
        return inside
    }
}
