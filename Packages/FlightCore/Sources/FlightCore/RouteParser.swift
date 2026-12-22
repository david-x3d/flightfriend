import Foundation

public protocol WaypointLookup {
    /// All waypoints with exactly this identifier, anywhere in the world.
    func waypoints(ident: String) -> [Waypoint]
}

public struct RouteNote: Hashable, Sendable {
    public enum Kind: String, Hashable, Sendable {
        /// Not found in any data set. The point is missing from the route.
        case unknown
        /// Airway geometry is not available, so the leg is flown direct.
        case airwayAsDirect
        /// SID or STAR names are skipped.
        case procedureSkipped
        case invalidRadial
    }
    public let token: String
    public let kind: Kind
}

public struct ParsedRoute: Hashable, Sendable {
    public var waypoints: [Waypoint] = []
    public var cruiseTas: Double?
    public var altitudeFt: Double?
    public var notes: [RouteNote] = []
}

/// Reads routes as pilots type them: idents, DCT, airways, coordinates,
/// radial/distance, speed/level groups and runways, in any case and with any separators.
public enum RouteParser {
    /// `near` helps to choose between points with the same name when a route is entered in flight.
    public static func parse(_ text: String, lookup: WaypointLookup, date: Date = Date(), near: Coordinate? = nil) -> ParsedRoute {
        var route = ParsedRoute()
        var candidates: [[Waypoint]] = []
        let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;>→–"))
        let tokens = text.uppercased().components(separatedBy: separators).filter { !$0.isEmpty && $0 != "-" }

        for (index, token) in tokens.enumerated() {
            if ["DCT", "VFR", "IFR"].contains(token) { continue }
            if applySpeedLevel(token, &route) { continue }
            if let c = coordinate(token) {
                candidates.append([Waypoint(kind: .coordinate, ident: token, coordinate: c)])
                continue
            }
            var name = token, runway: String?
            if let slash = token.firstIndex(of: "/") {
                let tail = String(token[token.index(after: slash)...])
                name = String(token[..<slash])
                if match(tail, #"^(?:RW)?(\d{2}[LRC]?)$"#) != nil { runway = tail.replacingOccurrences(of: "RW", with: "") }
                else if !applySpeedLevel(tail, &route) {
                    route.notes.append(RouteNote(token: token, kind: .unknown))
                    continue
                }
            }
            var found = lookup.waypoints(ident: name)
            if found.isEmpty, let m = match(name, #"^([A-Z]{4})\d{4}$"#) {
                found = lookup.waypoints(ident: m[1]) // Departure time or elapsed time, as in a filed plan.
            }
            if !found.isEmpty {
                candidates.append(found.map { var w = $0; w.runway = runway; return w })
                continue
            }
            if let m = match(name, #"^([A-Z]{2,5})(\d{3})(\d{3})$"#) {
                let bases = lookup.waypoints(ident: m[1])
                guard let radial = Double(m[2]), radial <= 360, let distance = Double(m[3]) else {
                    route.notes.append(RouteNote(token: token, kind: .invalidRadial))
                    continue
                }
                guard !bases.isEmpty else {
                    route.notes.append(RouteNote(token: token, kind: .unknown))
                    continue
                }
                candidates.append(bases.map { base in
                    let bearing = radial + MagneticModel.declination(at: base.coordinate, date: date)
                    return Waypoint(kind: .radial, ident: name, name: base.name,
                                    coordinate: Geo.destination(base.coordinate, bearing: bearing, distance: distance))
                })
                continue
            }
            let isInside = index > 0 && index < tokens.count - 1
            if isInside, match(name, #"^[UKST]?[ABGRHJVWLMNPQTYZ]\d{1,3}[A-Z]?$"#) != nil {
                route.notes.append(RouteNote(token: token, kind: .airwayAsDirect))
            } else if isInside, match(name, #"^[A-Z]{3,5}\d[A-Z]$"#) != nil {
                route.notes.append(RouteNote(token: token, kind: .procedureSkipped))
            } else {
                route.notes.append(RouteNote(token: token, kind: .unknown))
            }
        }
        route.waypoints = shortest(candidates, near: near)
        return route
    }

    /// Idents repeat worldwide. Pick the combination with the shortest total route.
    static func shortest(_ candidates: [[Waypoint]], near: Coordinate? = nil) -> [Waypoint] {
        guard var costs = candidates.first?.map({ w in penalty(w) + (near.map { Geo.distance($0, w.coordinate) } ?? 0) }) else { return [] }
        var back: [[Int]] = []
        for (previous, current) in zip(candidates, candidates.dropFirst()) {
            var next: [Double] = [], from: [Int] = []
            for w in current {
                let options = previous.indices.map { costs[$0] + Geo.distance(previous[$0].coordinate, w.coordinate) }
                let best = options.indices.min { options[$0] < options[$1] }!
                next.append(options[best] + penalty(w)); from.append(best)
            }
            costs = next; back.append(from)
        }
        var index = costs.indices.min { costs[$0] < costs[$1] }!
        var result = [candidates[candidates.count - 1][index]]
        for level in back.indices.reversed() {
            index = back[level][index]
            result.append(candidates[level][index])
        }
        var route: [Waypoint] = []
        for w in result.reversed() where route.last.map({ Geo.distance($0.coordinate, w.coordinate) > 0.05 }) ?? true { route.append(w) }
        return route
    }

    /// Prefers a VOR over an NDB with the same name a few miles away.
    private static func penalty(_ w: Waypoint) -> Double { w.name.hasSuffix(" NDB") ? 10 : 0 }

    public static func coordinate(_ token: String) -> Coordinate? {
        let t = token.uppercased()
        func signed(_ v: Double, _ h: String) -> Double { h == "S" || h == "W" ? -v : v }
        if let m = match(t, #"^([NS])(\d{1,2}(?:\.\d+)?)/?([EW])(\d{1,3}(?:\.\d+)?)$"#), let a = Double(m[2]), let b = Double(m[4]) {
            let c = Coordinate(signed(a, m[1]), signed(b, m[3]))
            return c.isValid ? c : nil
        }
        if let m = match(t, #"^(-?\d{1,2}\.\d+)/(-?\d{1,3}\.\d+)$"#), let a = Double(m[1]), let b = Double(m[2]) {
            let c = Coordinate(a, b)
            return c.isValid ? c : nil
        }
        // Degrees, degrees+minutes or degrees+minutes+seconds.
        if let m = match(t, #"^(\d{2})(\d{2})?(\d{2})?([NS])/?(\d{3})(\d{2})?(\d{2})?([EW])$"#) {
            let v = m.map { Double($0) ?? 0 }
            guard v[2] < 60, v[3] < 60, v[6] < 60, v[7] < 60 else { return nil }
            let c = Coordinate(signed(v[1] + v[2] / 60 + v[3] / 3600, m[4]), signed(v[5] + v[6] / 60 + v[7] / 3600, m[8]))
            return c.isValid ? c : nil
        }
        return nil
    }

    private static func applySpeedLevel(_ token: String, _ route: inout ParsedRoute) -> Bool {
        guard let m = match(token, #"^(?:(N|K)(\d{4})|M(\d{3}))(?:([FASM])(\d{3,4})|VFR)?$"#) else { return false }
        if let digits = Double(m[5]) {
            switch m[4] {
            case "F", "A": route.altitudeFt = digits * 100
            default: route.altitudeFt = digits * 10 / 0.3048 // tens of meters
            }
        }
        if let v = Double(m[2]) {
            route.cruiseTas = m[1] == "K" ? v / 1.852 : v
        } else if let mach = Double(m[3]) {
            let kelvin = max(216.65, 288.15 - 0.0019812 * (route.altitudeFt ?? 36000))
            route.cruiseTas = mach / 100 * 38.967854 * kelvin.squareRoot()
        }
        return true
    }

    /// Full match with capture groups; unmatched groups are empty strings.
    static func match(_ s: String, _ pattern: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } ?? "" }
    }

    /// Text form of a plan that this parser reads back.
    public static func text(for plan: FlightPlan) -> String {
        plan.waypoints.map { w in
            let ident: String
            if w.kind == .map || w.kind == .reportingPoint || w.ident.contains(" ") || w.ident.isEmpty {
                let c = w.coordinate
                ident = String(format: "%@%.4f/%@%.4f", c.latitude < 0 ? "S" : "N", abs(c.latitude), c.longitude < 0 ? "W" : "E", abs(c.longitude))
            } else { ident = w.ident }
            return w.runway.map { ident + "/" + $0 } ?? ident
        }.joined(separator: " ")
    }
}
