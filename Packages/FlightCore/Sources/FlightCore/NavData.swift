import Foundation

/// One direction of a runway. Details that not every source has are optional.
public struct Runway: Codable, Hashable, Sendable {
    public var designator: String
    public var trueHeading: Double?
    public var lengthM: Double?
    public var widthM: Double?
    /// openAIP code.
    public var surface: Int?
    public var isClosed: Bool
    public var isMain: Bool
    public var threshold: Coordinate?
    public var isLighted: Bool?
    public var toraM: Double?
    public var ldaM: Double?
    public var displacedM: Double?
    public var pcn: String?
    public var hasPapi: Bool?
    /// For example "ILS IABC 110.30".
    public var approachAid: String?
}

/// Both directions of the same strip, as pilots name it: "07/25".
public struct RunwayStrip: Hashable, Identifiable, Sendable {
    public let ends: [Runway]
    public var name: String { ends.map(\.designator).joined(separator: "/") }
    public var id: String { name }

    /// Longest first.
    public static func strips(_ runways: [Runway]) -> [RunwayStrip] {
        var rest = runways, out: [RunwayStrip] = []
        while !rest.isEmpty {
            let r = rest.removeFirst()
            if let other = opposite(r.designator), let i = rest.firstIndex(where: { normal($0.designator) == other }) {
                out.append(RunwayStrip(ends: [r, rest.remove(at: i)].sorted { $0.designator < $1.designator }))
            } else { out.append(RunwayStrip(ends: [r])) }
        }
        func length(_ s: RunwayStrip) -> Double { s.ends.compactMap(\.lengthM).max() ?? 0 }
        return out.sorted { (length($1), $0.name) < (length($0), $1.name) }
    }

    private static func parts(_ designator: String) -> (Int, String)? {
        let digits = designator.prefix { $0.isNumber }
        return Int(digits).map { ($0, String(designator.dropFirst(digits.count))) }
    }
    private static func normal(_ designator: String) -> String { parts(designator).map { "\($0.0)\($0.1)" } ?? designator }
    private static func opposite(_ designator: String) -> String? {
        guard let (number, side) = parts(designator), (1...36).contains(number) else { return nil }
        let other = side.hasPrefix("L") ? "R" + side.dropFirst() : side.hasPrefix("R") ? "L" + side.dropFirst() : side
        return "\(number > 18 ? number - 18 : number + 18)\(other)"
    }

    /// Reads one line of the bundled runway list, both directions at once.
    public static func bundled(_ line: Substring) -> [Runway] {
        let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard f.count >= 12 else { return [] }
        func meters(_ i: Int) -> Double? { Double(f[i]).map { ($0 * 0.3048).rounded() } }
        return [(1, 8, 10), (2, 9, 11)].filter { !f[$0.0].isEmpty }.map { name, heading, displaced in
            Runway(designator: f[name], trueHeading: Double(f[heading]), lengthM: meters(3), widthM: meters(4), surface: Int(f[5]),
                   isClosed: f[7] == "1", isMain: false, isLighted: f[6] == "1" ? true : nil, displacedM: meters(displaced))
        }
    }
}

public struct RadioFrequency: Codable, Hashable, Sendable {
    public var value: String
    public var type: Int?
    public var name: String?
    public var isPrimary: Bool
}

public struct Airport: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: Int, Codable, Sendable {
        case airport = 0, glider, airfield, international, heliportMilitary, military, ultralight, heliport, closed
        case airfieldIfr, water, strip, agricultural, altiport
    }
    public var id: String
    public var name: String
    public var icao: String?
    public var kind: Kind
    public var coordinate: Coordinate
    public var elevationFt: Double?
    public var needsPermission = false, isPrivate = false, hasSkydiving = false, isWinchOnly = false
    public var fuels: [FuelGrade] = []
    public var frequencies: [RadioFrequency] = []
    public var runways: [Runway] = []

    public var ident: String { icao ?? name }
    public var mainRunway: Runway? { runways.first(where: \.isMain) ?? runways.max { ($0.lengthM ?? 0) < ($1.lengthM ?? 0) } }
    public var hasTower: Bool { frequencies.contains { $0.type == 14 } }
    public var waypoint: Waypoint { Waypoint(kind: .airport, ident: ident, name: name, coordinate: coordinate, elevationFt: elevationFt) }
}

public struct AltitudeLimit: Codable, Hashable, Sendable {
    public enum Unit: Int, Codable, Sendable { case meter = 0, feet = 1, flightLevel = 6 }
    public enum Datum: Int, Codable, Sendable { case ground = 0, seaLevel, standard }
    public var value: Double
    public var unit: Unit
    public var datum: Datum

    public init(value: Double, unit: Unit, datum: Datum) { self.value = value; self.unit = unit; self.datum = datum }

    /// Chart notation. Altitudes are feet MSL unless marked AGL.
    public var label: String { label(in: .feet) }

    /// Metres carry their unit because charts are in feet. Flight levels stay as they are.
    public func label(in shown: UnitSettings.Altitude) -> String {
        if unit == .flightLevel { return "FL " + String(Int(value)) }
        if datum == .ground && value == 0 { return "GND" }
        let feet = unit == .meter ? value / 0.3048 : value
        return "\(Int(shown.scale.show(feet).rounded()))" + (shown == .meters ? " m" : "") + (datum == .ground ? " AGL" : "")
    }
}

public struct Airspace: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var type: Int
    public var icaoClass: Int?
    public var lower: AltitudeLimit
    public var upper: AltitudeLimit
    public var byNotam: Bool
    public var frequency: String?
    public var rings: [[Coordinate]]

    public enum Style: String, Sendable { case restricted, controlled, zone, other }

    public var style: Style {
        switch type {
        case 1, 2, 3, 8, 9: .restricted
        case 4, 7, 13, 14, 26: .controlled
        case 5, 6, 22, 23, 24: .zone
        default: (icaoClass ?? 8) <= 3 ? .controlled : .other
        }
    }

    /// FIR, UIR and ACC sectors cover whole countries and would only hide the map.
    public var isShownOnMap: Bool { ![10, 11, 12, 27, 33, 35].contains(type) && lowerFt < 20000 }
    public var lowerFt: Double { lower.unit == .flightLevel ? lower.value * 100 : lower.unit == .meter ? lower.value / 0.3048 : lower.value }

    public var typeLabel: String {
        let names = [1: "R", 2: "D", 3: "P", 4: "CTR", 5: "TMZ", 6: "RMZ", 7: "TMA", 8: "TRA", 9: "TSA", 13: "ATZ", 14: "MATZ",
                     15: "AWY", 16: "MTR", 17: "Alert", 18: "Warning", 21: "Glider", 23: "TIZ", 24: "TIA", 25: "MTA", 26: "CTA"]
        let letters = ["A", "B", "C", "D", "E", "F", "G"]
        let letter = icaoClass.flatMap { letters.indices.contains($0) ? letters[$0] : nil }
        return [names[type], letter].compactMap { $0 }.joined(separator: " ")
    }

    public func contains(_ c: Coordinate) -> Bool {
        guard let outer = rings.first else { return false }
        return Polygon.contains(c, ring: outer) && !rings.dropFirst().contains { Polygon.contains(c, ring: $0) }
    }
}

public struct Navaid: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var ident: String
    public var name: String
    /// DME, TACAN, NDB, VOR, VOR-DME, VORTAC, DVOR, DVOR-DME, DVORTAC
    public var type: Int
    public var frequency: String?
    public var coordinate: Coordinate

    public static let typeNames = ["DME", "TACAN", "NDB", "VOR", "VOR-DME", "VORTAC", "DVOR", "DVOR-DME", "DVORTAC"]
    public var typeName: String { Self.typeNames.indices.contains(type) ? Self.typeNames[type] : "" }
    public var waypoint: Waypoint { Waypoint(kind: .navaid, ident: ident, name: name + " " + typeName, coordinate: coordinate) }
}

public struct Obstacle: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var coordinate: Coordinate
    public var heightFt: Double
    /// Ground elevation; nil when the source has none.
    public var elevationFt: Double?
}

public struct ReportingPoint: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var isCompulsory: Bool
    public var coordinate: Coordinate
    public var waypoint: Waypoint { Waypoint(kind: .reportingPoint, ident: name, name: "VRP", coordinate: coordinate) }
}

/// openAIP Core API v1. Enum codes follow the published response schemas.
public enum OpenAIP {
    public static let keyHeader = "x-openaip-api-key"

    public static func url(_ endpoint: String, country: String, page: Int, limit: Int = 1000) -> URL? {
        var c = URLComponents(string: "https://api.core.openaip.net/api/" + endpoint)
        c?.queryItems = [URLQueryItem(name: "country", value: country), URLQueryItem(name: "limit", value: "\(limit)"), URLQueryItem(name: "page", value: "\(page)")]
        return c?.url
    }

    /// Skips malformed records instead of losing the whole page.
    private struct Lossy<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }
    private struct Page<T: Decodable>: Decodable { let items: [Lossy<T>]; let nextPage: Int? }
    private struct Point: Decodable {
        let coordinates: [Double]
        var coordinate: Coordinate? { coordinates.count >= 2 ? Coordinate(coordinates[1], coordinates[0]) : nil }
    }
    private struct Value: Decodable { let value: Double }
    private struct Limit: Decodable {
        let value: Double, unit: Int, referenceDatum: Int
        var limit: AltitudeLimit { AltitudeLimit(value: value, unit: .init(rawValue: unit) ?? .feet, datum: .init(rawValue: referenceDatum) ?? .seaLevel) }
    }
    private struct Freq: Decodable { let value: String; let type: Int?; let name: String?; let primary: Bool? }

    private struct RawAirport: Decodable {
        struct Services: Decodable { let fuelTypes: [Int]? }
        struct Strip: Decodable {
            struct Dimension: Decodable { let length: Value?; let width: Value? }
            struct Surface: Decodable { let mainComposite: Int?; let pcn: String? }
            struct Declared: Decodable { let tora: Value?; let lda: Value? }
            struct Aid: Decodable { let identifier: String?; let type: Int?; let frequency: Channel? }
            struct Channel: Decodable { let value: String }
            struct Threshold: Decodable { let geometry: Point? }
            let designator: String?; let trueHeading: Double?; let operations: Int?; let mainRunway: Bool?
            let surface: Surface?; let dimension: Dimension?; let thresholdLocation: Threshold?
            let declaredDistance: Declared?; let pilotCtrlLighting: Bool?; let lightingSystem: [Int]?; let visualApproachAids: [Int]?; let instrumentApproachAids: [Lossy<Aid>]?
        }
        let _id: String; let name: String?; let icaoCode: String?; let type: Int; let geometry: Point; let elevation: Value?
        let ppr: Bool?; let `private`: Bool?; let skydiveActivity: Bool?; let winchOnly: Bool?
        let services: Services?; let frequencies: [Lossy<Freq>]?; let runways: [Lossy<Strip>]?
    }
    private struct RawAirspace: Decodable {
        struct Shape: Decodable { let coordinates: [[[Double]]] }
        let _id: String; let name: String?; let type: Int; let icaoClass: Int?; let geometry: Shape
        let lowerLimit: Limit; let upperLimit: Limit; let byNotam: Bool?; let frequencies: [Lossy<Freq>]?
    }
    private struct RawNavaid: Decodable {
        struct Channel: Decodable { let value: String }
        let _id: String; let name: String?; let identifier: String?; let type: Int; let geometry: Point; let frequency: Channel?
    }
    private struct RawObstacle: Decodable { let _id: String; let geometry: Point; let height: Value?; let elevation: Value? }
    private struct RawPoint: Decodable { let _id: String; let name: String?; let compulsory: Bool?; let geometry: Point }

    private static func page<T: Decodable, U>(_ data: Data, _ type: T.Type, _ map: (T) -> U?) throws -> (items: [U], next: Int?) {
        let p = try JSONDecoder().decode(Page<T>.self, from: data)
        return (p.items.compactMap { $0.value.flatMap(map) }, p.nextPage)
    }

    private static let feet = 1 / 0.3048

    public static func airports(_ data: Data) throws -> (items: [Airport], next: Int?) {
        try page(data, RawAirport.self) { r in
            guard let c = r.geometry.coordinate else { return nil }
            var a = Airport(id: r._id, name: r.name ?? r.icaoCode ?? "", icao: r.icaoCode.flatMap { $0.isEmpty ? nil : $0 },
                            kind: .init(rawValue: r.type) ?? .airfield, coordinate: c, elevationFt: r.elevation.map { $0.value * feet })
            a.needsPermission = r.ppr ?? false; a.isPrivate = r.private ?? false
            a.hasSkydiving = r.skydiveActivity ?? false; a.isWinchOnly = r.winchOnly ?? false
            a.fuels = (r.services?.fuelTypes ?? []).compactMap(FuelGrade.init(rawValue:))
            a.frequencies = (r.frequencies ?? []).compactMap(\.value).map {
                RadioFrequency(value: $0.value, type: $0.type, name: $0.name, isPrimary: $0.primary ?? false)
            }.sorted { $0.isPrimary && !$1.isPrimary }
            a.runways = (r.runways ?? []).compactMap(\.value).compactMap { s in
                guard let d = s.designator else { return nil }
                // ILS before a localizer alone. Other aids belong to these.
                let aid = (s.instrumentApproachAids ?? []).compactMap(\.value).filter { ($0.type ?? 9) <= 2 }.min { ($0.type ?? 9) < ($1.type ?? 9) }
                func positive(_ v: Value?) -> Double? { v.flatMap { $0.value > 0 ? $0.value : nil } }
                return Runway(designator: d, trueHeading: s.trueHeading, lengthM: s.dimension?.length?.value, widthM: s.dimension?.width?.value,
                              surface: s.surface?.mainComposite, isClosed: (s.operations ?? 0) != 0, isMain: s.mainRunway ?? false,
                              threshold: s.thresholdLocation?.geometry?.coordinate,
                              isLighted: s.pilotCtrlLighting == true || s.lightingSystem?.isEmpty == false ? true : nil,
                              toraM: positive(s.declaredDistance?.tora), ldaM: positive(s.declaredDistance?.lda), pcn: s.surface?.pcn.flatMap { $0.isEmpty ? nil : $0 },
                              hasPapi: s.visualApproachAids?.contains(1) == true ? true : nil,
                              approachAid: aid.map { a in [["ILS", "LOC", "LDA"][a.type ?? 0], a.identifier, a.frequency?.value].compactMap { $0 }.joined(separator: " ") })
            }
            return a
        }
    }

    public static func airspaces(_ data: Data) throws -> (items: [Airspace], next: Int?) {
        try page(data, RawAirspace.self) { r in
            let rings = r.geometry.coordinates.map { $0.compactMap { $0.count >= 2 ? Coordinate($0[1], $0[0]) : nil } }.filter { $0.count >= 4 }
            guard !rings.isEmpty else { return nil }
            let f = (r.frequencies ?? []).compactMap(\.value)
            return Airspace(id: r._id, name: r.name ?? "", type: r.type, icaoClass: r.icaoClass, lower: r.lowerLimit.limit, upper: r.upperLimit.limit,
                            byNotam: r.byNotam ?? false, frequency: (f.first { $0.primary == true } ?? f.first)?.value, rings: rings)
        }
    }

    public static func navaids(_ data: Data) throws -> (items: [Navaid], next: Int?) {
        try page(data, RawNavaid.self) { r in
            guard let c = r.geometry.coordinate, let ident = r.identifier else { return nil }
            return Navaid(id: r._id, ident: ident, name: r.name ?? "", type: r.type, frequency: r.frequency?.value, coordinate: c)
        }
    }

    public static func obstacles(_ data: Data) throws -> (items: [Obstacle], next: Int?) {
        try page(data, RawObstacle.self) { r in
            guard let c = r.geometry.coordinate, let h = r.height?.value, h > 0 else { return nil }
            return Obstacle(id: r._id, coordinate: c, heightFt: h * feet, elevationFt: r.elevation.map { $0.value * feet })
        }
    }

    public static func reportingPoints(_ data: Data) throws -> (items: [ReportingPoint], next: Int?) {
        try page(data, RawPoint.self) { r in
            guard let c = r.geometry.coordinate, let n = r.name else { return nil }
            return ReportingPoint(id: r._id, name: n, isCompulsory: r.compulsory ?? false, coordinate: c)
        }
    }
}

/// Detailed data for one downloaded country.
public struct CountryData: Codable, Sendable {
    public var country: String
    public var updated: Date
    public var airports: [Airport] = []
    public var airspaces: [Airspace] = []
    public var navaids: [Navaid] = []
    public var obstacles: [Obstacle] = []
    public var reportingPoints: [ReportingPoint] = []
    public init(country: String, updated: Date) { self.country = country; self.updated = updated }
}

/// Searchable waypoints: detailed downloads first, the bundled world directory as fallback.
public struct NavIndex: WaypointLookup, Sendable {
    private var byIdent: [String: [Waypoint]] = [:]
    private var searchable: [(key: String, waypoint: Waypoint, rank: Int)] = []
    /// Sorted by ident. So many points would slow down the search through all names.
    private var old: [Waypoint] = []

    private static let own = Dictionary(uniqueKeysWithValues: RoutePoints.all.map { ($0.ident, $0) })

    public init() {}

    /// `remembered` holds points from imported files and saved plans, so they also work as typed text.
    /// `old` holds points from 2013, which give way to every other source.
    public init(world: [Waypoint], countries: [CountryData], remembered: [Waypoint] = [], old: [Waypoint] = []) {
        for w in RoutePoints.all { add(named(w, from: world), rank: 1) }
        for c in countries {
            for a in c.airports { add(a.waypoint, rank: a.icao == nil ? 2 : 0) }
            for n in c.navaids { add(n.waypoint, rank: 1) }
            for p in c.reportingPoints { add(p.waypoint, rank: 3) }
        }
        for w in world { add(w, rank: w.kind == .airport ? 4 : 5) }
        remember(remembered)
        self.old = old.filter { w in byIdent[w.ident]?.contains { Geo.distance($0.coordinate, w.coordinate) < OldFixes.radiusNM } != true }
            .sorted { $0.ident < $1.ident }
        for w in self.old { byIdent[w.ident, default: []].append(w) }
    }

    public mutating func remember(_ waypoints: [Waypoint]) {
        for w in waypoints where !w.ident.isEmpty && !w.ident.contains(" ") { add(w, rank: 6) }
    }

    /// Uses the full name of the bundled radio beacon, such as "Limoges VOR-DME", at the given position.
    private func named(_ w: Waypoint, from world: [Waypoint]) -> Waypoint {
        guard w.kind == .navaid, let known = world.first(where: { $0.ident == w.ident && $0.kind == .navaid && Geo.distance($0.coordinate, w.coordinate) < 1 }) else { return w }
        var w = w
        w.name = known.name
        return w
    }

    private mutating func add(_ w: Waypoint, rank: Int) {
        let ident = w.ident.uppercased()
        if w.kind != .airport, let own = Self.own[ident], own.id != w.id, Geo.distance(own.coordinate, w.coordinate) < RoutePoints.radiusNM { return }
        // The world directory repeats downloaded points; keep the detailed one.
        if rank >= 4, byIdent[ident]?.contains(where: { ($0.kind == w.kind || rank > 5) && Geo.distance($0.coordinate, w.coordinate) < 3 }) == true { return }
        byIdent[ident, default: []].append(w)
        searchable.append((Self.fold(ident + " " + w.name), w, rank))
    }

    static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")).uppercased()
    }

    public func waypoints(ident: String) -> [Waypoint] { byIdent[ident.uppercased()] ?? [] }

    public func search(_ text: String, near: Coordinate?, limit: Int = 40) -> [Waypoint] {
        let q = Self.fold(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !q.isEmpty else { return [] }
        var hits: [(score: Double, waypoint: Waypoint)] = []
        for entry in searchable {
            let ident = entry.waypoint.ident.uppercased()
            let base: Double
            if ident == q { base = 0 } else if ident.hasPrefix(q) { base = 1000 }
            else if entry.key.contains(" " + q) { base = 2000 } else if q.count > 2 && entry.key.contains(q) { base = 4000 } else { continue }
            let distance = near.map { Geo.distance($0, entry.waypoint.coordinate) } ?? 0
            hits.append((base + Double(entry.rank) * 40 + min(distance, 900), entry.waypoint))
        }
        var low = 0, high = old.count
        while low < high { let middle = (low + high) / 2; if old[middle].ident < q { low = middle + 1 } else { high = middle } }
        for w in old[low...].prefix(while: { $0.ident.hasPrefix(q) }) {
            hits.append(((w.ident == q ? 280.0 : 1280.0) + (near.map { min(Geo.distance($0, w.coordinate), 900) } ?? 0), w))
        }
        return hits.sorted { $0.score < $1.score }.prefix(limit).map(\.waypoint)
    }

    /// Bundled tab-separated files generated from OurAirports (public domain).
    public static func world(airports: String, navaids: String) -> [Waypoint] {
        var out: [Waypoint] = []
        for line in airports.split(separator: "\n") {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard f.count >= 5, let lat = Double(f[2]), let lon = Double(f[3]) else { continue }
            out.append(Waypoint(kind: .airport, ident: String(f[0]), name: String(f[1]), coordinate: Coordinate(lat, lon), elevationFt: Double(f[4])))
        }
        for line in navaids.split(separator: "\n") {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard f.count >= 5, let lat = Double(f[2]), let lon = Double(f[3]) else { continue }
            out.append(Waypoint(kind: .navaid, ident: String(f[0]), name: f[1] + " " + f[4], coordinate: Coordinate(lat, lon)))
        }
        return out
    }
}
