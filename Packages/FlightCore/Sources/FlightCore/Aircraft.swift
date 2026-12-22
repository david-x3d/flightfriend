import Foundation

public enum FuelUnit: String, Codable, CaseIterable, Sendable {
    case liters = "L", usGallons = "USG"

    public func convert(_ value: Double, to other: FuelUnit) -> Double {
        if self == other { return value }
        return self == .usGallons ? value * 3.785411784 : value / 3.785411784
    }
}

/// Aircraft profile. Property names follow Swift style, JSON keys follow the published schema.
public struct Aircraft: Codable, Hashable, Identifiable, Sendable {
    public static let schemaVersion = 1
    /// Local identity, not part of the file format.
    public var id = UUID()
    public var identity = Identity()
    public var equipment = Equipment()
    public var performance = Performance()
    public var fuel = Fuel()
    public var safety = Safety()
    /// Optional, because many pilots enter it later.
    public var balance: WeightBalance?

    public init() {}

    enum CodingKeys: String, CodingKey {
        case version = "schema_version", identity = "flugzeug", equipment = "ausruestung"
        case performance = "leistung", fuel, safety = "sicherheit_item_19", balance = "masse_schwerpunkt"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        identity = try c.decode(Identity.self, forKey: .identity)
        equipment = try c.decode(Equipment.self, forKey: .equipment)
        performance = try c.decode(Performance.self, forKey: .performance)
        fuel = try c.decode(Fuel.self, forKey: .fuel)
        safety = try c.decode(Safety.self, forKey: .safety)
        balance = try c.decodeIfPresent(WeightBalance.self, forKey: .balance)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(Self.schemaVersion, forKey: .version)
        try c.encode(identity, forKey: .identity)
        try c.encode(equipment, forKey: .equipment)
        try c.encode(performance, forKey: .performance)
        try c.encode(fuel, forKey: .fuel)
        try c.encode(safety, forKey: .safety)
        try c.encodeIfPresent(balance, forKey: .balance)
    }

    public struct Identity: Codable, Hashable, Sendable {
        public var registration = "", icaoType = "", model = "", colors = ""
        public var wakeCategory = "L", homeBase = "", owner = "", modeS = ""
        public init() {}
        enum CodingKeys: String, CodingKey {
            case registration = "kennung", icaoType = "icao_typ", model = "hersteller_modell"
            case colors = "farbe_markierungen", wakeCategory = "wake_category", homeBase = "heimatplatz"
            case owner = "halter", modeS = "mode_s_hex"
        }
    }

    public struct Equipment: Codable, Hashable, Sendable {
        public var comNav = "", transponder = "", pbn = "", remarks = ""
        public init() {}
        enum CodingKeys: String, CodingKey {
            case comNav = "com_nav_icao_10a", transponder = "transponder_icao_10b", pbn, remarks = "bemerkungen_item_18"
        }
    }

    public struct Performance: Codable, Hashable, Sendable {
        public var cruiseTas = 0.0, ceilingFt = 0.0
        public var climb = Climb(), cruise = Cruise(), descent = Descent()
        public init() {}
        enum CodingKeys: String, CodingKey {
            case cruiseTas = "tas_reise_kt", ceilingFt = "dienstgipfelhoehe_ft"
            case climb = "steigen", cruise = "reise", descent = "sinken"
        }
        public struct Climb: Codable, Hashable, Sendable {
            public var iasKt = 0.0, rateFpm = 0.0, flow = 0.0
            public init() {}
            enum CodingKeys: String, CodingKey { case iasKt = "ias_kt", rateFpm = "rate_fpm", flow = "verbrauch_h" }
        }
        public struct Cruise: Codable, Hashable, Sendable {
            public var flow = 0.0
            public init() {}
            enum CodingKeys: String, CodingKey { case flow = "verbrauch_h" }
        }
        public struct Descent: Codable, Hashable, Sendable {
            public var rateFpm = 0.0, flow = 0.0
            public init() {}
            enum CodingKeys: String, CodingKey { case rateFpm = "rate_fpm", flow = "verbrauch_h" }
        }
    }

    public struct Fuel: Codable, Hashable, Sendable {
        public var grade = "AVGAS 100LL", unit = FuelUnit.liters
        public var usable = 0.0, taxi = 0.0, reserveMinutes = 30.0
        public init() {}
        enum CodingKeys: String, CodingKey {
            case grade = "sorte", unit = "einheit", usable = "nutzbar", taxi, reserveMinutes = "reserve_min"
        }
    }

    public struct Safety: Codable, Hashable, Sendable {
        public var radio = Radio(), survival = Survival(), jackets = Jackets(), dinghies = Dinghies(), other = Other()
        public init() {}
        enum CodingKeys: String, CodingKey {
            case radio = "notfunk", survival, jackets = "schwimmwesten", dinghies, other = "weitere"
        }
        public struct Radio: Codable, Hashable, Sendable {
            public var uhf = false, vhf = false, elt = false
            public init() {}
            enum CodingKeys: String, CodingKey { case uhf = "uhf_243", vhf = "vhf_121_5", elt }
        }
        public struct Survival: Codable, Hashable, Sendable {
            public var polar = false, desert = false, maritime = false, jungle = false
            public init() {}
        }
        public struct Jackets: Codable, Hashable, Sendable {
            public var carried = false, light = false, fluorescein = false, uhf = false, vhf = false
            public init() {}
            enum CodingKeys: String, CodingKey { case carried = "vorhanden", light = "licht", fluorescein, uhf, vhf }
        }
        public struct Dinghies: Codable, Hashable, Sendable {
            public var count = 0, seats = 0, covered = false, color = ""
            public init() {}
            enum CodingKeys: String, CodingKey { case count = "anzahl", seats = "plaetze", covered = "abgedeckt", color = "farbe" }
        }
        public struct Other: Codable, Hashable, Sendable {
            public var extinguisher = false, firstAid = false, oxygen = false, parachute = false
            public init() {}
            enum CodingKeys: String, CodingKey {
                case extinguisher = "feuerloescher", firstAid = "erste_hilfe", oxygen = "sauerstoff", parachute = "rettungsschirm"
            }
        }
    }
}

/// One problem in an imported file, with the exact path so the user can find it.
public struct ImportIssue: Hashable, Sendable {
    public enum Expected: String, Sendable { case number, wholeNumber, text, yesNo, group, list }
    public enum Kind: Hashable, Sendable {
        case unreadable
        case unsupportedVersion(String)
        case missing
        case wrongType(expected: Expected, found: String)
        case outOfRange(min: Double, max: Double)
        case notAllowed(options: [String])
        case tooFew(minimum: Int)
    }
    public let path: String
    public let kind: Kind
}

public struct AircraftImportError: Error, Equatable {
    public let issues: [ImportIssue]
}

public enum AircraftFile {
    public static func export(_ aircraft: Aircraft, language: AircraftLanguage = .german) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return Data(language.translate(String(decoding: try encoder.encode(aircraft), as: UTF8.self)).utf8)
    }

    /// Reads a file with German or English field names and reports every problem at once instead of
    /// stopping at the first. Problems are named in the language of the file.
    public static func parse(_ data: Data) throws -> Aircraft {
        guard let file = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let root = AircraftLanguage.normalized(file) as? [String: Any] else {
            throw AircraftImportError(issues: [ImportIssue(path: "", kind: .unreadable)])
        }
        do { return try parse(root) } catch let error as AircraftImportError {
            let language = AircraftLanguage.detect(file)
            throw AircraftImportError(issues: error.issues.map { ImportIssue(path: language.path($0.path), kind: $0.kind) })
        }
    }

    private static func parse(_ root: [String: Any]) throws -> Aircraft {
        var r = Reader()
        switch root["schema_version"] {
        case nil: r.add("schema_version", .missing)
        case let v? where (v as? NSNumber)?.intValue == Aircraft.schemaVersion && !(v is String): break
        case let v?: throw AircraftImportError(issues: [ImportIssue(path: "schema_version", kind: .unsupportedVersion("\(v)"))])
        }
        var a = Aircraft()

        let f = r.group(root, "flugzeug", required: true)
        a.identity.registration = r.text(f, "kennung", required: true)
        a.identity.icaoType = r.text(f, "icao_typ")
        a.identity.model = r.text(f, "hersteller_modell")
        a.identity.colors = r.text(f, "farbe_markierungen")
        a.identity.wakeCategory = r.text(f, "wake_category", default: "L", options: ["L", "M", "H", "J"])
        a.identity.homeBase = r.text(f, "heimatplatz").uppercased()
        a.identity.owner = r.text(f, "halter")
        a.identity.modeS = r.text(f, "mode_s_hex").uppercased()

        let e = r.group(root, "ausruestung")
        a.equipment.comNav = r.text(e, "com_nav_icao_10a")
        a.equipment.transponder = r.text(e, "transponder_icao_10b")
        a.equipment.pbn = r.text(e, "pbn")
        a.equipment.remarks = r.text(e, "bemerkungen_item_18")

        let l = r.group(root, "leistung", required: true)
        a.performance.cruiseTas = r.number(l, "tas_reise_kt", 20...1000)
        a.performance.ceilingFt = r.number(l, "dienstgipfelhoehe_ft", 1000...60000)
        let climb = r.group(l, "steigen", required: true)
        a.performance.climb.iasKt = r.number(climb, "ias_kt", 20...500)
        a.performance.climb.rateFpm = r.number(climb, "rate_fpm", 50...10000)
        a.performance.climb.flow = r.number(climb, "verbrauch_h", 0...20000)
        a.performance.cruise.flow = r.number(r.group(l, "reise", required: true), "verbrauch_h", 0.1...20000)
        let descent = r.group(l, "sinken", required: true)
        a.performance.descent.rateFpm = r.number(descent, "rate_fpm", 50...10000)
        a.performance.descent.flow = r.number(descent, "verbrauch_h", 0...20000)

        let fuel = r.group(root, "fuel", required: true)
        a.fuel.grade = r.text(fuel, "sorte")
        a.fuel.unit = FuelUnit(rawValue: r.text(fuel, "einheit", default: "L", required: true, options: FuelUnit.allCases.map(\.rawValue))) ?? .liters
        a.fuel.usable = r.number(fuel, "nutzbar", 1...500000)
        a.fuel.taxi = r.number(fuel, "taxi", 0...10000)
        a.fuel.reserveMinutes = r.number(fuel, "reserve_min", 0...600)

        let s = r.group(root, "sicherheit_item_19")
        let radio = r.group(s, "notfunk")
        a.safety.radio.uhf = r.flag(radio, "uhf_243")
        a.safety.radio.vhf = r.flag(radio, "vhf_121_5")
        a.safety.radio.elt = r.flag(radio, "elt")
        let survival = r.group(s, "survival")
        a.safety.survival.polar = r.flag(survival, "polar")
        a.safety.survival.desert = r.flag(survival, "desert")
        a.safety.survival.maritime = r.flag(survival, "maritime")
        a.safety.survival.jungle = r.flag(survival, "jungle")
        let jackets = r.group(s, "schwimmwesten")
        a.safety.jackets.carried = r.flag(jackets, "vorhanden")
        a.safety.jackets.light = r.flag(jackets, "licht")
        a.safety.jackets.fluorescein = r.flag(jackets, "fluorescein")
        a.safety.jackets.uhf = r.flag(jackets, "uhf")
        a.safety.jackets.vhf = r.flag(jackets, "vhf")
        let dinghies = r.group(s, "dinghies")
        a.safety.dinghies.count = r.whole(dinghies, "anzahl")
        a.safety.dinghies.seats = r.whole(dinghies, "plaetze")
        a.safety.dinghies.covered = r.flag(dinghies, "abgedeckt")
        a.safety.dinghies.color = r.text(dinghies, "farbe")
        let other = r.group(s, "weitere")
        a.safety.other.extinguisher = r.flag(other, "feuerloescher")
        a.safety.other.firstAid = r.flag(other, "erste_hilfe")
        a.safety.other.oxygen = r.flag(other, "sauerstoff")
        a.safety.other.parachute = r.flag(other, "rettungsschirm")

        let w = r.group(root, "masse_schwerpunkt")
        if !w.absent {
            var b = WeightBalance()
            b.massUnit = MassUnit(rawValue: r.text(w, "einheit_masse", default: "KG", required: true, options: MassUnit.allCases.map(\.rawValue))) ?? .kilograms
            b.armUnit = r.text(w, "einheit_hebel", default: "M", required: true, options: WeightBalance.armUnits)
            b.emptyMass = r.number(w, "leermasse", 1...1_000_000)
            b.emptyArm = r.number(w, "leermasse_hebel", -100_000...100_000)
            b.maxTakeoffMass = r.number(w, "max_startmasse", 1...1_000_000)
            b.maxLandingMass = r.present(w, "max_landemasse") == nil ? 0 : r.number(w, "max_landemasse", 0...1_000_000)
            b.fuelArm = r.number(w, "fuel_hebel", -100_000...100_000)
            b.fuelDensity = r.number(w, "fuel_dichte_kg_l", 0.5...1.1)
            b.stations = r.list(w, "stationen").map { g in
                WeightBalance.Station(name: r.text(g, "name", required: true), arm: r.number(g, "hebel", -100_000...100_000),
                                      maximum: r.present(g, "max") == nil ? 0 : r.number(g, "max", 0...1_000_000))
            }
            let corners = r.list(w, "grenzen", minimum: 3)
            b.envelope = corners.map { WeightBalance.Corner(arm: r.number($0, "hebel", -100_000...100_000), mass: r.number($0, "masse", 0...1_000_000)) }
            a.balance = b
        }

        guard r.issues.isEmpty else { throw AircraftImportError(issues: r.issues) }
        return a
    }

    private struct Group { let path: String; let values: [String: Any]; let absent: Bool }

    private struct Reader {
        var issues: [ImportIssue] = []

        mutating func add(_ path: String, _ kind: ImportIssue.Kind) { issues.append(ImportIssue(path: path, kind: kind)) }

        mutating func group(_ root: [String: Any], _ key: String, required: Bool = false) -> Group {
            group(Group(path: "", values: root, absent: false), key, required: required)
        }

        mutating func group(_ parent: Group, _ key: String, required: Bool = false) -> Group {
            let path = parent.path.isEmpty ? key : parent.path + "." + key
            guard let value = present(parent, key) else {
                if required && !parent.absent { add(path, .missing) }
                return Group(path: path, values: [:], absent: true)
            }
            guard let values = value as? [String: Any] else {
                add(path, .wrongType(expected: .group, found: describe(value)))
                return Group(path: path, values: [:], absent: true)
            }
            return Group(path: path, values: values, absent: false)
        }

        /// Entries are numbered from 1 in messages, for example "stationen[2]".
        mutating func list(_ parent: Group, _ key: String, minimum: Int = 0) -> [Group] {
            let path = parent.path + "." + key
            guard let value = present(parent, key) else {
                if minimum > 0 { add(path, .missing) }
                return []
            }
            guard let items = value as? [Any] else {
                add(path, .wrongType(expected: .list, found: describe(value)))
                return []
            }
            if items.count < minimum { add(path, .tooFew(minimum: minimum)) }
            var out: [Group] = []
            for (i, item) in items.enumerated() {
                let name = path + "[\(i + 1)]"
                if let values = item as? [String: Any] { out.append(Group(path: name, values: values, absent: false)) }
                else { add(name, .wrongType(expected: .group, found: describe(item))) }
            }
            return out
        }

        func present(_ g: Group, _ key: String) -> Any? {
            guard let v = g.values[key], !(v is NSNull) else { return nil }
            return v
        }

        func isBool(_ v: Any) -> Bool {
            guard let n = v as? NSNumber else { return false }
            // The type differs between Apple platforms and Linux. 1.0 must stay a number on both.
            return String(cString: n.objCType) == "c" || ["true", "false"].contains("\(v)")
        }

        func describe(_ v: Any) -> String {
            if let s = v as? String { return s }
            if v is [Any] { return "[…]" }
            if v is [String: Any] { return "{…}" }
            return isBool(v) ? ((v as? Bool) == true ? "true" : "false") : "\(v)"
        }

        mutating func text(_ g: Group, _ key: String, default fallback: String = "", required: Bool = false, options: [String]? = nil) -> String {
            let path = g.path + "." + key
            guard let v = present(g, key) else {
                if required && !g.absent { add(path, .missing) }
                return fallback
            }
            guard let s = (v as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) else {
                add(path, .wrongType(expected: .text, found: describe(v)))
                return fallback
            }
            if required && s.isEmpty { add(path, .missing) }
            if let options, !options.contains(s.uppercased()) {
                if s.isEmpty && !required { return fallback }
                if !s.isEmpty { add(path, .notAllowed(options: options)) }
                return fallback
            }
            return options == nil ? s : s.uppercased()
        }

        mutating func number(_ g: Group, _ key: String, _ range: ClosedRange<Double>) -> Double {
            let path = g.path + "." + key
            guard let v = present(g, key) else {
                if !g.absent { add(path, .missing) }
                return 0
            }
            guard !isBool(v), !(v is String), let n = (v as? NSNumber)?.doubleValue else {
                add(path, .wrongType(expected: .number, found: describe(v)))
                return 0
            }
            guard range.contains(n) else {
                add(path, .outOfRange(min: range.lowerBound, max: range.upperBound))
                return 0
            }
            return n
        }

        mutating func whole(_ g: Group, _ key: String) -> Int {
            let path = g.path + "." + key
            guard let v = present(g, key) else { return 0 }
            guard !isBool(v), !(v is String), let n = (v as? NSNumber)?.doubleValue, n.rounded() == n else {
                add(path, .wrongType(expected: .wholeNumber, found: describe(v)))
                return 0
            }
            guard (0...999).contains(n) else {
                add(path, .outOfRange(min: 0, max: 999))
                return 0
            }
            return Int(n)
        }

        mutating func flag(_ g: Group, _ key: String) -> Bool {
            guard let v = present(g, key) else { return false }
            guard isBool(v), let b = v as? Bool else {
                add(g.path + "." + key, .wrongType(expected: .yesNo, found: describe(v)))
                return false
            }
            return b
        }
    }
}

public extension ImportIssue {
    static let unreadableFile = ImportIssue(path: "", kind: .unreadable)
}
