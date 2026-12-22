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
    // Values come in the internal unit and leave in the chosen one, with its symbol.
    static func distanceParts(_ nm: Double) -> (value: String, unit: String) {
        let s = Units.now.distance.scale, v = s.show(nm)
        return (number(v, abs(v) < 100 ? 1 : 0), s.symbol)
    }
    static func dist(_ nm: Double) -> String { let p = distanceParts(nm); return p.value + " " + p.unit }
    static func inUnit(_ value: Double, _ s: UnitScale) -> String { number(s.show(value), s.digits) + " " + s.symbol }
    static func speed(_ knots: Double) -> String { inUnit(knots, Units.now.speed.scale) }
    static func wind(_ knots: Double) -> String { inUnit(knots, Units.now.wind.scale) }
    static func windNumber(_ knots: Double) -> String { let s = Units.now.wind.scale; return number(s.show(knots), s.digits) }
    static func altitude(_ feet: Double) -> String { inUnit(feet, Units.now.altitude.scale) }
    static func verticalSpeed(_ fpm: Double) -> (value: String, unit: String) {
        let s = Units.now.verticalSpeed.scale
        return (s.digits == 0 ? number((fpm / 50).rounded() * 50) : number(s.show(fpm), s.digits), s.symbol)
    }
    static func mass(_ value: Double, _ unit: MassUnit) -> String { inUnit(value, Units.now.massScale(unit)) }
    /// Rounds up, because "0 kg too heavy" would look fine.
    static func excessMass(_ value: Double, _ unit: MassUnit) -> String { let s = Units.now.massScale(unit); return number(s.show(value).rounded(.up)) + " " + s.symbol }
    /// Temperature and dew point.
    static func temperatures(_ m: Metar) -> String {
        let unit = Units.now.temperature
        func one(_ v: Double?) -> String { v.map { number(unit.show($0)) } ?? "–" }
        return one(m.temperature) + " / " + one(m.dewPoint) + " " + unit.rawValue
    }
    static func pressure(_ hPa: Double) -> String {
        let s = Units.now.pressure.scale
        return (s.digits == 0 ? String(Int(hPa)) : number(s.show(hPa), s.digits)) + " " + s.symbol
    }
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
    static func local(_ date: Date, _ zone: TimeZone = .current) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = zone
        return date.formatted(style)
    }
    static func day(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .omitted) }
    static func fuel(_ value: Double, _ unit: FuelUnit) -> String { inUnit(value, Units.now.fuelScale(unit)) }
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
        let u = Units.now
        func plain(_ v: Double, _ s: UnitScale) -> (String, String) { (Fmt.number(s.show(v), s.digits), s.symbol) }
        switch self {
        case .knots(let v): return plain(v, u.speed.scale)
        case .feet(let v):
            let step = u.altitude == .feet ? 10.0 : 5
            return (Fmt.number((u.altitude.scale.show(v) / step).rounded() * step), u.altitude.rawValue)
        case .feetPerMinute(let v): return Fmt.verticalSpeed(v)
        case .nauticalMiles(let v): return Fmt.distanceParts(v)
        case .meters(let v): return plain(v, u.runway.scale)
        case .degreesMagnetic(let v): return (Fmt.course(v), "M")
        case .duration(let m): return (Fmt.duration(minutes: m), "h")
        case .utc(let d): return (Fmt.utc(d), "")
        case .local(let d): return (Fmt.local(d), "LT")
        case .zoned(let d, let zone): return (Fmt.local(d, zone), "LT")
        case .fuel(let v, let unit): return plain(v, u.fuelScale(unit))
        case .ident(let s): return (s, "")
        case .offset(let v): return (Fmt.number(abs(u.distance.scale.show(v)), 2), u.distance.rawValue + (abs(v) < 0.005 ? "" : v > 0 ? " R" : " L"))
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
