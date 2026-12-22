import Foundation

/// One change of route in flight, kept in the log.
public struct RouteChange: Codable, Hashable, Sendable {
    public var time: Date
    /// All waypoints, separated by spaces.
    public var from: String
    public var to: String
    /// The waypoint flown to after the change.
    public var next: String
    public var position: Coordinate?
}

/// A flight in progress, with everything needed to go on after the app was closed.
public struct RunningFlight: Codable, Sendable {
    public var log: TrackLog
    public var takeoff: Date
    public var fuel: FuelEstimator?
    public var navigator: Navigator
    public var detector: FlightDetector
    /// Stored together with the navigator, so that route and active waypoint always match. Missing in older files.
    public var plan: FlightPlan?

    public init(log: TrackLog, takeoff: Date, fuel: FuelEstimator?, navigator: Navigator, detector: FlightDetector, plan: FlightPlan?) {
        self.log = log; self.takeoff = takeoff; self.fuel = fuel
        self.navigator = navigator; self.detector = detector; self.plan = plan
    }

    /// Replaces only the route. Time, track and fuel used so far, the aircraft, the load and the wind stay.
    public mutating func change(to route: NewRoute, position: Coordinate?, at time: Date) {
        guard var p = plan, route.waypoints.indices.contains(route.target) else { return }
        let before = p.waypoints
        p.waypoints = route.waypoints
        p.name = route.name
        plan = p
        navigator.direct(to: route.target, from: position, isChosen: route.target != route.suggested)
        func text(_ w: [Waypoint]) -> String { w.map(\.ident).joined(separator: " ") }
        log.routeChanges = (log.routeChanges ?? []) + [RouteChange(time: time, from: text(before), to: text(p.waypoints), next: route.waypoints[route.target].ident, position: position)]
        // The entry keeps the airport where the flight began, also when the new route starts elsewhere.
        if let old = before.last?.ident, let new = p.waypoints.last?.ident, old != new { log.title = (log.departure ?? before[0].ident) + " – " + new }
    }

    /// Goes back to the route of `before`. What was flown since then stays.
    public mutating func undo(to before: RunningFlight) {
        plan = before.plan
        navigator = before.navigator
        log.title = before.log.title
        log.routeChanges = before.log.routeChanges
    }

    /// The app may stay closed for hours on a long flight. Starting over would show full tanks.
    public func canResume(at time: Date) -> Bool {
        guard let end = log.end else { return false }
        return time.timeIntervalSince(end) < (detector.isFlying ? 4 * 3600 : 20 * 60)
    }
}

/// A route chosen in flight, before the pilot confirms it.
public struct NewRoute: Hashable, Sendable {
    public var name: String
    public var waypoints: [Waypoint]
    /// Index of the waypoint to fly to first. The pilot can change it.
    public var target: Int
    /// The waypoint the app proposed.
    public let suggested: Int

    /// A destination alone becomes a direct route from the present position.
    public init?(name: String = "", waypoints: [Waypoint], fix: Fix?) {
        var points = waypoints.map { w in var w = w; w.id = UUID(); return w }
        if points.count == 1, let fix { points.insert(Waypoint(kind: .map, ident: "PPOS", coordinate: fix.coordinate), at: 0) }
        guard points.count > 1 else { return nil }
        self.name = name
        self.waypoints = points
        suggested = fix.map { Self.next(from: $0.coordinate, track: $0.track, waypoints: points) } ?? 1
        target = suggested
    }

    /// The first waypoint that is still ahead: the end of the nearest leg, or a later one if that
    /// would mean turning back.
    static func next(from position: Coordinate, track: Double?, waypoints w: [Waypoint]) -> Int {
        var best = 1, bestScore = Double.infinity
        for i in w.indices.dropFirst() {
            let a = w[i - 1].coordinate, b = w[i].coordinate
            let along = Geo.trackOffset(position, from: a, to: b).along
            var score = Geo.distance(position, Geo.nearest(to: position, from: a, to: b))
            // On a way out and back over the same points, the leg in flight direction is meant.
            if let track, abs(Geo.difference(Geo.bearing(a, b), track)) > 90 { score += 10 }
            // Equally near: at a corner the leg after it counts, else the earlier one. A round trip ends where it began.
            if score < bestScore - 0.01 || (score <= bestScore + 0.01 && along <= 0) {
                bestScore = min(score, bestScore)
                // Still well before the start of the whole route.
                best = i == 1 && along <= 0 && score > 5 ? 0 : i
            }
        }
        let sharp = 75.0
        while best < w.count - 1 {
            let here = w[best].coordinate, out = Geo.bearing(here, w[best + 1].coordinate)
            let isPlannedTurn = best > 0 && abs(Geo.difference(out, Geo.bearing(w[best - 1].coordinate, here))) > sharp
            guard Geo.distance(position, here) < 0.3 || (!isPlannedTurn && abs(Geo.difference(out, Geo.bearing(position, here))) > sharp) else { break }
            best += 1
        }
        return best
    }

    /// Progress as it would be right after the change.
    public func progress(fix: Fix, plan: FlightPlan) -> RouteProgress? {
        var p = plan, n = Navigator()
        p.waypoints = waypoints
        n.direct(to: target, from: fix.coordinate)
        return RouteProgress(fix: fix, plan: p, navigator: n)
    }
}

extension FlightPlan {
    /// The part still to fly, beginning at the present position and altitude. The simulator goes on with it.
    public func remaining(from fix: Fix, target: Int) -> FlightPlan {
        var p = self
        p.waypoints = [Waypoint(kind: .map, ident: "PPOS", coordinate: fix.coordinate, elevationFt: fix.altitudeFt)] + waypoints.dropFirst(target)
        p.departureTime = fix.time
        return p
    }
}
