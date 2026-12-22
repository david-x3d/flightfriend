import Foundation

public struct Fix: Codable, Hashable, Sendable {
    public var time: Date
    public var coordinate: Coordinate
    public var altitudeFt: Double
    /// Knots; nil when the receiver has no valid speed.
    public var groundSpeed: Double?
    /// Degrees true; nil when stationary or invalid.
    public var track: Double?
    public var horizontalAccuracyM: Double
    public var verticalAccuracyM: Double

    public init(time: Date, coordinate: Coordinate, altitudeFt: Double, groundSpeed: Double?, track: Double?,
                horizontalAccuracyM: Double, verticalAccuracyM: Double) {
        self.time = time; self.coordinate = coordinate; self.altitudeFt = altitudeFt
        self.groundSpeed = groundSpeed; self.track = track
        self.horizontalAccuracyM = horizontalAccuracyM; self.verticalAccuracyM = verticalAccuracyM
    }
}

/// Progress through the plan. Value type so it can be stored and tested without UI.
public struct Navigator: Codable, Hashable, Sendable {
    /// Index of the waypoint being flown to.
    public private(set) var target = 1
    /// Start of the active leg after a Direct-To; nil follows the planned leg.
    public private(set) var directFrom: Coordinate?

    public init() {}

    public mutating func reset() { target = 1; directFrom = nil }

    public mutating func direct(to index: Int, from position: Coordinate?) {
        target = index
        directFrom = position
    }

    public func legStart(_ waypoints: [Waypoint]) -> Coordinate? {
        if let directFrom { return directFrom }
        return target > 0 && target <= waypoints.count ? waypoints[target - 1].coordinate : nil
    }

    /// Moves to the next leg once the waypoint is abeam or behind.
    public mutating func update(position: Coordinate, waypoints: [Waypoint]) {
        while target < waypoints.count - 1, target >= 0, let start = legStart(waypoints) {
            let end = waypoints[target].coordinate, length = Geo.distance(start, end)
            let offset = Geo.trackOffset(position, from: start, to: end)
            guard Geo.distance(position, end) < 0.3 || (offset.along >= length && abs(offset.cross) < 5) else { return }
            target += 1
            directFrom = nil
        }
    }
}

public struct RouteProgress: Hashable, Sendable {
    public struct Target: Hashable, Sendable {
        public let ident: String
        public let distance: Double
        public let trueBearing: Double
        public let minutes: Double?
        public let eta: Date?
    }
    public let next: Target
    public let destination: Target
    public let desiredTrack: Double
    /// Nautical miles, positive right of course.
    public let crossTrack: Double

    public init?(fix: Fix, plan: FlightPlan, navigator: Navigator) {
        let points = plan.waypoints
        guard points.indices.contains(navigator.target), let start = navigator.legStart(points), let last = points.last else { return nil }
        let to = points[navigator.target], here = fix.coordinate
        let toNext = Geo.distance(here, to.coordinate)
        var rest = toNext
        for i in navigator.target..<(points.count - 1) { rest += Geo.distance(points[i].coordinate, points[i + 1].coordinate) }
        func target(_ w: Waypoint, _ distance: Double) -> Target {
            let minutes = fix.groundSpeed.flatMap { $0 >= 20 ? distance / $0 * 60 : nil }
            return Target(ident: w.ident, distance: distance, trueBearing: Geo.bearing(here, w.coordinate),
                          minutes: minutes, eta: minutes.map { fix.time.addingTimeInterval($0 * 60) })
        }
        next = target(to, toNext)
        destination = target(last, rest)
        let offset = Geo.trackOffset(here, from: start, to: to.coordinate)
        crossTrack = offset.cross
        // Course at the present position, not at the start of a long great-circle leg.
        let abeam = Geo.destination(start, bearing: Geo.bearing(start, to.coordinate), distance: max(0, offset.along))
        desiredTrack = Geo.distance(abeam, to.coordinate) > 0.05 ? Geo.bearing(abeam, to.coordinate) : Geo.bearing(start, to.coordinate)
    }
}

/// Estimates fuel remaining from elapsed time and vertical speed. It does not measure fuel.
public struct FuelEstimator: Codable, Hashable, Sendable {
    public private(set) var remaining: Double
    private var last: Fix?

    public init(block: Double, taxi: Double) { remaining = max(0, block - taxi) }

    public mutating func update(_ fix: Fix, performance: Aircraft.Performance) {
        defer { last = fix }
        guard let last, (fix.groundSpeed ?? 0) > 30 else { return }
        let dt = fix.time.timeIntervalSince(last.time)
        // Also counts the time during which the app was closed in flight.
        guard dt > 0, dt < 4 * 3600 else { return }
        let fpm = (fix.altitudeFt - last.altitudeFt) / dt * 60
        let flow = fpm > 200 ? performance.climb.flow : fpm < -200 ? performance.descent.flow : performance.cruise.flow
        remaining = max(0, remaining - flow * dt / 3600)
    }
}
