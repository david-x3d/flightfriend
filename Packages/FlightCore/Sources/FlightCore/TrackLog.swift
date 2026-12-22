import Foundation

public struct TrackLog: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var title: String
    public var aircraft: String
    public var points: [Fix]
    /// Missing in logs written before routes could be changed in flight.
    public var routeChanges: [RouteChange]?
    /// Where the flight began, for the title after a change of destination.
    public var departure: String?

    public init(title: String, aircraft: String, points: [Fix] = [], departure: String? = nil) {
        self.title = title; self.aircraft = aircraft; self.points = points; self.departure = departure
    }

    /// Drops points on the ground after a long gap: the app was opened again some time after the landing.
    public mutating func trimAfterGap() {
        guard let gap = points.indices.dropFirst().last(where: { points[$0].time.timeIntervalSince(points[$0 - 1].time) > 20 * 60 }),
              !points[gap...].contains(where: { ($0.groundSpeed ?? 0) > 40 }) else { return }
        points.removeSubrange(gap...)
    }

    public var start: Date? { points.first?.time }
    public var end: Date? { points.last?.time }
    public var duration: TimeInterval { (end ?? .distantPast).timeIntervalSince(start ?? .distantPast) }
    public var distance: Double { zip(points, points.dropFirst()).reduce(0) { $0 + Geo.distance($1.0.coordinate, $1.1.coordinate) } }
    public var maxAltitudeFt: Double? { points.map(\.altitudeFt).max() }
    public var maxGroundSpeed: Double? { points.compactMap(\.groundSpeed).max() }

    /// Interpolated position for the replay.
    public func fix(at time: Date) -> Fix? {
        guard let first = points.first, let last = points.last else { return nil }
        if time <= first.time { return first }
        if time >= last.time { return last }
        var low = 0, high = points.count - 1
        while high - low > 1 {
            let mid = (low + high) / 2
            if points[mid].time <= time { low = mid } else { high = mid }
        }
        let a = points[low], b = points[high], span = b.time.timeIntervalSince(a.time)
        let f = span > 0 ? time.timeIntervalSince(a.time) / span : 0
        var out = a
        out.time = time
        out.coordinate = Geo.destination(a.coordinate, bearing: Geo.bearing(a.coordinate, b.coordinate), distance: Geo.distance(a.coordinate, b.coordinate) * f)
        out.altitudeFt = a.altitudeFt + (b.altitudeFt - a.altitudeFt) * f
        if let p = a.groundSpeed, let q = b.groundSpeed { out.groundSpeed = p + (q - p) * f }
        if let p = a.track, let q = b.track { out.track = Geo.normalize(p + Geo.difference(q, p) * f) }
        return out
    }

    public var gpx: String {
        let iso = ISO8601DateFormatter()
        func escape(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        }
        let body = points.map {
            String(format: "<trkpt lat=\"%.6f\" lon=\"%.6f\"><ele>%.1f</ele><time>%@</time></trkpt>",
                   $0.coordinate.latitude, $0.coordinate.longitude, $0.altitudeFt * 0.3048, iso.string(from: $0.time))
        }.joined(separator: "\n")
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="flightfriend" xmlns="http://www.topografix.com/GPX/1/1">
        <trk><name>\(escape(title))</name><trkseg>
        \(body)
        </trkseg></trk></gpx>
        """
    }
}

/// Starts after 10 s above 40 kt and ends after 60 s below 30 kt.
public struct FlightDetector: Codable, Sendable {
    public enum Event: Sendable { case takeoff, landing }
    public private(set) var isFlying = false
    private var since: Date?

    public init() {}

    public mutating func update(_ fix: Fix) -> Event? {
        guard let gs = fix.groundSpeed else { return nil }
        guard isFlying ? gs < 30 : gs > 40 else { since = nil; return nil }
        guard let since else { self.since = fix.time; return nil }
        guard fix.time.timeIntervalSince(since) >= (isFlying ? 60 : 10) else { return nil }
        self.since = nil
        isFlying.toggle()
        return isFlying ? .takeoff : .landing
    }
}
