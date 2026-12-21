import SwiftUI

/// Color has fixed meaning: cyan can be touched, magenta is the active route,
/// green is normal, amber needs attention, red needs action.
enum Ink {
    static let bg = Color(hex: 0x0B0E11)
    static let panel = Color(hex: 0x14191E)
    static let raised = Color(hex: 0x20282F)
    static let line = Color(hex: 0x313B44)
    static let text = Color(hex: 0xF3F6F8)
    static let muted = Color(hex: 0xA3B0BB)
    static let touch = Color(hex: 0x62D4EE)
    static let route = Color(hex: 0xFF66F0)
    static let ok = Color(hex: 0x62DF8D)
    static let caution = Color(hex: 0xFFB833)
    static let warning = Color(hex: 0xFF5048)
    static let airspace = Color(hex: 0x7FA8FF)
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

extension Font {
    /// Instrument readout: tabular digits so values do not jitter while they update.
    static func readout(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight).monospacedDigit()
    }
}

enum Fmt {
    static func number(_ value: Double, _ digits: Int = 0) -> String {
        value.formatted(.number.precision(.fractionLength(digits)))
    }
    /// Radio frequencies and codes keep a decimal point in every language.
    static func frequency(_ mhz: Double) -> String { String(format: "%.3f", mhz) }
    static func course(_ degrees: Double) -> String { String(format: "%03d°", Int(degrees.rounded())) }
    static func duration(minutes: Double) -> String {
        let m = Int(minutes.rounded())
        return String(format: "%d:%02d", m / 60, m % 60)
    }
    static func utc(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .gmt
        f.dateFormat = "HH:mm'Z'"
        return f.string(from: date)
    }
    static func local(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
    static func day(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .omitted) }
}
