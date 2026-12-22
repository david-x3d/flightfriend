import Foundation

public struct Notam: Codable, Hashable, Identifiable, Sendable {
    public enum Category: String, Codable, CaseIterable, Sendable {
        case fuel, aerodromeClosed, runwayClosed, runway, taxiway, hours, services, navigation, lighting, obstacle, airspace, other
        /// Shown first and highlighted because it can make the airport unusable for you.
        public var isCritical: Bool { self == .fuel || self == .aerodromeClosed || self == .runwayClosed }
    }
    public let id: String
    public let locations: [String]
    public let text: String
    public let schedule: String?
    public let start: Date
    /// Nil means permanent.
    public let end: Date?
    public let isEstimated: Bool
    public let subject: String
    public let condition: String

    public init(id: String, locations: [String], text: String, schedule: String? = nil, start: Date, end: Date?,
                isEstimated: Bool = false, subject: String, condition: String) {
        self.id = id; self.locations = locations; self.text = text; self.schedule = schedule
        self.start = start; self.end = end; self.isEstimated = isEstimated
        self.subject = subject; self.condition = condition
    }

    public func isActive(from: Date, to: Date) -> Bool { start <= to && (end ?? .distantFuture) >= from }

    /// Uses the ICAO Q-code first and the plain text where the code is too general.
    public var category: Category {
        let t = text.uppercased()
        func has(_ pattern: String) -> Bool { t.range(of: pattern, options: .regularExpression) != nil }
        let closed = condition == "LC" || condition == "AC"
        if subject == "FU" || has(#"\b(FUEL|AVGAS|MOGAS|JET ?A-?1|UL ?91|KRAFTSTOFF)\b.{0,60}\b(NOT AVBL|NOT AVAILABLE|UNAVAILABLE|U/S|UNSERVICEABLE|NIL|LIMITED|NICHT VERF)"#)
            || has(#"\b(NO|KEIN)\b.{0,12}\b(FUEL|AVGAS|MOGAS|KRAFTSTOFF)\b"#) { return .fuel }
        if subject == "FA" && closed || has(#"\b(AD|AERODROME|AIRPORT) (IS )?(CLSD|CLOSED)\b"#) { return .aerodromeClosed }
        if subject == "MR" && closed || has(#"\bRWY [0-9LRC/ ]+(IS )?(CLSD|CLOSED)\b"#) { return .runwayClosed }
        if subject == "FA" && condition == "AH" || has(#"\b(OPR|OPERATIONAL) HOURS?\b"#) { return .hours }
        switch subject.first {
        case "M": return subject == "MX" || subject == "MK" || subject == "MP" ? .taxiway : .runway
        case "L": return .lighting
        case "N", "I", "G": return .navigation
        case "O": return .obstacle
        case "R", "W", "A": return .airspace
        case "F", "S", "C", "P": return .services
        default: return .other
        }
    }
}

/// autorouter.aero NOTAM API. Data comes from the EUROCONTROL European AIS Database.
public enum Autorouter {
    private struct Page: Decodable { let total: Int; let rows: [Row] }
    private struct Row: Decodable {
        let id: Int; let series: String?; let number: Int?; let year: Int?
        let itema: [String]; let itemd: String?; let iteme: String?
        let startvalidity: Double; let endvalidity: Double?
        let estimation: String?; let code23: String?; let code45: String?
    }
    public struct Token: Decodable, Sendable {
        public let access_token: String
        public let expires_in: Double
    }

    public static let tokenURL = URL(string: "https://api.autorouter.aero/v1.0/oauth2/token")!

    public static func tokenBody(user: String, password: String) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        func escape(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: allowed) ?? "" }
        return Data("grant_type=client_credentials&client_id=\(escape(user))&client_secret=\(escape(password))".utf8)
    }

    public static func url(airports: [String], from: Date, to: Date, offset: Int) -> URL? {
        guard let ids = try? JSONEncoder().encode(airports) else { return nil }
        var c = URLComponents(string: "https://api.autorouter.aero/v1.0/notam")
        c?.queryItems = [
            URLQueryItem(name: "itemas", value: String(decoding: ids, as: UTF8.self)),
            URLQueryItem(name: "offset", value: "\(offset)"), URLQueryItem(name: "limit", value: "100"),
            URLQueryItem(name: "startvalidity", value: "\(Int(from.timeIntervalSince1970))"),
            URLQueryItem(name: "endvalidity", value: "\(Int(to.timeIntervalSince1970))"),
        ]
        return c?.url
    }

    public static func decode(_ data: Data) throws -> (total: Int, notams: [Notam]) {
        let page = try JSONDecoder().decode(Page.self, from: data)
        return (page.total, page.rows.map { r in
            var id = "\(r.id)"
            if let s = r.series, let n = r.number, let y = r.year { id = String(format: "%@%04d/%02d", s, n, y % 100) }
            let end = r.endvalidity.flatMap { $0 >= 4_294_967_295 ? nil : Date(timeIntervalSince1970: $0) }
            return Notam(id: id, locations: r.itema, text: r.iteme ?? "", schedule: r.itemd,
                         start: Date(timeIntervalSince1970: r.startvalidity), end: end,
                         isEstimated: !(r.estimation ?? "").isEmpty, subject: r.code23 ?? "", condition: r.code45 ?? "")
        })
    }
}

/// Plain facts about an airport that a pilot should see before going there.
public enum AirportNotice: Hashable, Sendable {
    case closed
    case runwayClosed(String)
    case priorPermission
    case privateField
    case winchOnly
    case skydiving
    /// openAIP lists no fuel. The data may be incomplete, so this is not proof.
    case noFuelListed
    /// Fuel is listed, but not the grade in the aircraft profile.
    case gradeNotListed(available: [FuelGrade])

    public var isCritical: Bool {
        switch self {
        case .closed, .runwayClosed, .noFuelListed, .gradeNotListed: true
        default: false
        }
    }

    public static func notices(for airport: Airport, fuelGrade: String?) -> [AirportNotice] {
        var out: [AirportNotice] = []
        if airport.kind == .closed { out.append(.closed) }
        out += airport.runways.filter { $0.isClosed }.map { .runwayClosed($0.designator) }
        if airport.fuels.isEmpty {
            out.append(.noFuelListed)
        } else if let wanted = fuelGrade.flatMap(FuelGrade.init(text:)), !airport.fuels.contains(where: { $0.satisfies(wanted) }) {
            out.append(.gradeNotListed(available: airport.fuels))
        }
        if airport.needsPermission { out.append(.priorPermission) }
        if airport.isPrivate { out.append(.privateField) }
        if airport.isWinchOnly { out.append(.winchOnly) }
        if airport.hasSkydiving { out.append(.skydiving) }
        return out
    }
}

/// openAIP fuel type codes.
public enum FuelGrade: Int, Codable, CaseIterable, Sendable {
    case superPlus = 0, avgas, jetA, jetA1, jetB, diesel, ul91

    public var label: String {
        switch self {
        case .superPlus: "Super Plus"
        case .avgas: "AVGAS"
        case .jetA: "Jet A"
        case .jetA1: "Jet A-1"
        case .jetB: "Jet B"
        case .diesel: "Diesel"
        case .ul91: "AVGAS UL91"
        }
    }

    public init?(text: String) {
        let t = text.uppercased().filter { $0.isLetter || $0.isNumber }
        if t.contains("UL91") { self = .ul91 }
        else if t.contains("AVGAS") || t.contains("100LL") { self = .avgas }
        else if t.contains("JETA1") { self = .jetA1 }
        else if t.contains("JETB") { self = .jetB }
        else if t.contains("JETA") { self = .jetA }
        else if t.contains("DIESEL") { self = .diesel }
        else if t.contains("MOGAS") || t.contains("SUPER") { self = .superPlus }
        else { return nil }
    }

    func satisfies(_ wanted: FuelGrade) -> Bool {
        self == wanted || (self == .jetA && wanted == .jetA1) || (self == .jetA1 && wanted == .jetA)
    }
}
