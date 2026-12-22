import FlightCore
import SwiftUI

/// The interface itself is neutral. Color only carries meaning: magenta is the active route,
/// green is normal, amber needs attention, red needs action.
enum Ink {
    static let bg = Color(hex: 0x111213)
    static let panel = Color(hex: 0x1A1B1D)
    static let raised = Color(hex: 0x27292B)
    static let line = Color(hex: 0x3A3D40)
    static let text = Color(hex: 0xF3F6F8)
    static let muted = Color(hex: 0xA8ABAF)
    static let touch = Color(hex: 0xF3F6F8)
    /// Airports are blue on printed charts too.
    static let airport = Color(hex: 0x8DB8E8)
    /// Neutral data series, such as fuel for the trip.
    static let data = Color(hex: 0x8F959B)
    static let route = Color(hex: 0xFF66F0)
    static let ok = Color(hex: 0x62DF8D)
    static let caution = Color(hex: 0xFFB833)
    static let warning = Color(hex: 0xFF5048)
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// Looks up a key in the String Catalog and fills in arguments.
func L(_ key: String, _ args: String...) -> String {
    let format = Bundle.main.localizedString(forKey: key, value: nil, table: nil)
    return args.isEmpty ? format : String(format: format, arguments: args)
}

enum Fmt {
    static func number(_ value: Double, _ digits: Int = 0) -> String {
        guard value.isFinite else { return "–" }
        let v = (value * pow(10, Double(digits))).rounded() == 0 ? 0 : value // no "-0"
        return v.formatted(.number.precision(.fractionLength(digits)))
    }
    static func distance(_ nm: Double) -> String { number(nm, abs(nm) < 100 ? 1 : 0) }
    static func course(_ degrees: Double) -> String {
        let d = Int(degrees.rounded()) % 360
        return String(format: "%03d°", d == 0 ? 360 : d)
    }
    static func duration(minutes: Double) -> String {
        guard minutes.isFinite else { return "–" }
        let m = Int(max(0, minutes).rounded())
        return String(format: "%d:%02d", m / 60, m % 60)
    }
    private static let zulu: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "HH:mm'Z'"
        return f
    }()
    static func utc(_ date: Date) -> String { zulu.string(from: date) }
    static func local(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
    static func day(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .omitted) }
    static func fuel(_ value: Double, _ unit: FuelUnit) -> String { number(value, unit == .liters ? 0 : 1) + " " + unit.rawValue }
    static func age(_ date: Date, now: Date = Date()) -> String {
        let m = Int(max(0, now.timeIntervalSince(date)) / 60)
        if m < 90 { return L("age_minutes", "\(m)") }
        return m < 2880 ? L("age_hours", "\(m / 60)") : L("age_days", "\(m / 1440)")
    }
    static func coordinate(_ c: Coordinate) -> String {
        func part(_ v: Double, _ width: Int, _ pos: String, _ neg: String) -> String {
            let total = (abs(v) * 6000).rounded()
            return String(format: "%0\(width)d° %05.2f′ %@", Int(total / 6000), total.truncatingRemainder(dividingBy: 6000) / 100, v < 0 ? neg : pos)
        }
        return part(c.latitude, 2, "N", "S") + "  " + part(c.longitude, 3, "E", "W")
    }
}

extension DataFieldKind {
    /// Aviation abbreviations stay the same in every language.
    var label: String { L("field_\(rawValue)") }
    var explanation: String { L("fieldinfo_\(rawValue)") }
}

extension DataFieldValue {
    var parts: (value: String, unit: String) {
        switch self {
        case .knots(let v): (Fmt.number(v), "kt")
        case .feet(let v): (Fmt.number((v / 10).rounded() * 10), "ft")
        case .feetPerMinute(let v): (Fmt.number((v / 50).rounded() * 50), "fpm")
        case .nauticalMiles(let v): (Fmt.distance(v), "NM")
        case .meters(let v): (Fmt.number(v), "m")
        case .degreesMagnetic(let v): (Fmt.course(v), "M")
        case .duration(let m): (Fmt.duration(minutes: m), "h")
        case .utc(let d): (Fmt.utc(d), "")
        case .local(let d): (Fmt.local(d), "LT")
        case .fuel(let v, let u): (Fmt.number(v, u == .liters ? 0 : 1), u.rawValue)
        case .ident(let s): (s, "")
        case .offset(let v): (Fmt.number(abs(v), 2), abs(v) < 0.005 ? "NM" : v > 0 ? "NM R" : "NM L")
        }
    }
}

extension FlightCategory {
    var color: Color {
        switch self {
        case .vfr: Ink.ok
        case .mvfr: Color(hex: 0x6FA8FF)
        case .ifr: Ink.warning
        case .lifr: Ink.route
        }
    }
}

extension Notam.Category {
    var title: String { L("notam_\(rawValue)") }
    var symbol: String {
        switch self {
        case .fuel: "fuelpump.slash"
        case .aerodromeClosed, .runwayClosed: "xmark.octagon"
        case .runway, .taxiway: "road.lanes"
        case .hours: "clock"
        case .services: "wrench.and.screwdriver"
        case .navigation: "antenna.radiowaves.left.and.right"
        case .lighting: "lightbulb"
        case .obstacle: "exclamationmark.triangle"
        case .airspace: "square.dashed"
        case .other: "info.circle"
        }
    }
}

extension AirportNotice {
    var title: String {
        switch self {
        case .closed: L("notice_closed")
        case .runwayClosed(let r): L("notice_runway_closed", r)
        case .priorPermission: L("notice_ppr")
        case .privateField: L("notice_private")
        case .winchOnly: L("notice_winch")
        case .skydiving: L("notice_skydiving")
        case .noFuelListed: L("notice_no_fuel")
        case .gradeNotListed(let g): L("notice_grade", g.map(\.label).joined(separator: ", "))
        }
    }
    var symbol: String {
        switch self {
        case .closed, .runwayClosed: "xmark.octagon"
        case .noFuelListed, .gradeNotListed: "fuelpump.slash"
        case .priorPermission: "phone"
        case .privateField: "lock"
        case .winchOnly: "arrow.up.right"
        case .skydiving: "figure.fall"
        }
    }
}
