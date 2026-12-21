import SwiftUI

/// Fictional flight for the phase 1 mockup. Idents, places, frequencies and
/// aircraft values are invented; none of this may survive into live operation.
enum SampleFlight {
    struct Waypoint: Identifiable {
        let ident: String, x: Double, y: Double, alongNM: Double
        var id: String { ident }
    }
    struct Leg: Identifiable {
        let from: String, to: String
        let trueCourse, magneticCourse, windCorrection, heading, nm, groundSpeed, minutes, endMinute, liters: Double
        var id: String { to }
    }
    struct Airfield: Identifiable {
        let ident: String, name: String, x: Double, y: Double, runway: Double, controlled: Bool
        var id: String { ident }
    }

    static let points = [
        Waypoint(ident: "XNOR", x: 0, y: 0, alongNM: 0),
        Waypoint(ident: "EICHE", x: 17, y: -12, alongNM: 20.8),
        Waypoint(ident: "LND", x: 38, y: -24, alongNM: 45.0),
        Waypoint(ident: "XSEE", x: 58, y: -44, alongNM: 73.3),
    ]
    static let legs = [
        Leg(from: "XNOR", to: "EICHE", trueCourse: 125, magneticCourse: 121, windCorrection: 9,
            heading: 130, nm: 20.8, groundSpeed: 116, minutes: 10.7, endMinute: 10.7, liters: 6.5),
        Leg(from: "EICHE", to: "LND", trueCourse: 120, magneticCourse: 116, windCorrection: 8,
            heading: 124, nm: 24.2, groundSpeed: 118, minutes: 12.3, endMinute: 23.0, liters: 6.6),
        Leg(from: "LND", to: "XSEE", trueCourse: 135, magneticCourse: 131, windCorrection: 9,
            heading: 140, nm: 28.3, groundSpeed: 113, minutes: 15.0, endMinute: 38.0, liters: 6.4),
    ]
    static let airfields = [
        Airfield(ident: "XNOR", name: "Nordau", x: 0, y: 0, runway: 80, controlled: true),
        Airfield(ident: "XSEE", name: "Seeheim", x: 58, y: -44, runway: 130, controlled: true),
        Airfield(ident: "XGRU", name: "Grundlach", x: 33.4, y: -22.9, runway: 150, controlled: false),
        Airfield(ident: "XBIR", name: "Birkau", x: 14, y: -37, runway: 60, controlled: false),
        Airfield(ident: "XHOH", name: "Hohenfels", x: 45, y: 0, runway: 20, controlled: false),
        Airfield(ident: "XTAL", name: "Talheim", x: 66, y: -13, runway: 100, controlled: false),
        Airfield(ident: "XMOO", name: "Moorbach", x: 21, y: 4, runway: 170, controlled: false),
        Airfield(ident: "XWES", name: "Westrup", x: -14, y: -17, runway: 90, controlled: false),
    ]

    /// Where the demo flight stands. Every screen reads the same flight.
    enum Phase { case unplanned, planned, airborne, landed }

    struct Aircraft {
        var x: Double, y: Double, trueTrack: Double, groundSpeed: Double, altitude: Double
        var magneticTrack: Double { trueTrack - SampleFlight.variation }
    }

    static let variation = 4.0
    static let parked = Aircraft(x: 0, y: 0, trueTrack: 80, groundSpeed: 0, altitude: 1014)
    static let cruising = Aircraft(x: 29.6, y: -19.2, trueTrack: 120, groundSpeed: 118, altitude: 3480)
    /// Low and left of the route, used to show the terrain warning.
    static let nearTerrain = Aircraft(x: 34.6, y: -21.2, trueTrack: 72, groundSpeed: 116, altitude: 3080)

    static let totalNM = 73.3, totalMinutes = 38.0
    static let next = points[2], nextNM = 9.7, nextMinutes = 4.9
    static let elapsedMinutes = 18.1, flownNM = 35.3
    static let windFrom = 240.0, windSpeed = 18.0, trueAirspeed = 110.0, cruiseAltitude = 3500.0
    static let registration = "D-XMPL"

    static let departure = Date(timeIntervalSince1970: 1_797_847_500) // 2026-12-21 10:05Z
    static var eta: Date { at(minute: totalMinutes) }
    static func at(minute: Double) -> Date { departure.addingTimeInterval(minute * 60) }

    /// Recorded track of the finished demo flight.
    struct LogPoint: Identifiable {
        let minute, x, y, altitude, groundSpeed, terrain: Double
        var id: Double { minute }
    }
    static let log: [LogPoint] = stride(from: 0.0, through: totalMinutes, by: 0.25).map(logPoint)

    static func logPoint(_ minute: Double) -> LogPoint {
        let index = legs.firstIndex { minute <= $0.endMinute } ?? legs.count - 1
        let leg = legs[index], a = points[index], b = points[index + 1]
        let f = min(1, max(0, 1 - (leg.endMinute - minute) / leg.minutes))
        let x = a.x + (b.x - a.x) * f, y = a.y + (b.y - a.y) * f
        let ripple = sin(minute * 1.7) * 22 + sin(minute * 0.6) * 18
        let climb = min(1, minute / 6), descent = min(1, max(0, (totalMinutes - minute) / 8))
        var altitude = 3500 + ripple
        if climb < 1 { altitude = 1014 + (3500 - 1014) * climb }
        if descent < 1 { altitude = 1505 + (3500 - 1505) * descent }
        let speed = min(1, 0.55 + minute / 4) * min(1, 0.58 + (totalMinutes - minute) / 6)
        let terrain = min(altitude, Double(SampleTerrain.height(Float(x), Float(y))))
        return LogPoint(minute: minute, x: x, y: y, altitude: altitude,
                        groundSpeed: (leg.groundSpeed + sin(minute * 2.3) * 2.4) * speed, terrain: terrain)
    }
}

/// Fixed phase durations with a changeable block fuel, so both fuel states can be shown.
struct SampleFuel {
    struct Phase: Identifiable {
        let id: String, title: LocalizedStringKey, minutes: Double, liters: Double, color: Color
    }
    var block: Double
    static let usable = 200.0, reserveMinutes = 45.0, cruiseFlow = 32.0

    let phases = [
        Phase(id: "taxi", title: "fuel_taxi", minutes: 0, liters: 4, color: Color(hex: 0x8795A1)),
        Phase(id: "climb", title: "fuel_climb", minutes: 6, liters: 4, color: Color(hex: 0x9DB8FF)),
        Phase(id: "cruise", title: "fuel_cruise", minutes: 24, liters: 12.8, color: Color(hex: 0x5E8BE8)),
        Phase(id: "descent", title: "fuel_descent", minutes: 8, liters: 2.7, color: Color(hex: 0x3F5F9E)),
    ]
    var used: Double { phases.reduce(0) { $0 + $1.liters } }
    var reserve: Double { Self.reserveMinutes / 60 * Self.cruiseFlow }
    var required: Double { used + reserve }
    var landing: Double { block - used }
    var margin: Double { landing - reserve }
    /// Fuel left in cruise at the demo position.
    var now: Double { block - phases[0].liters - phases[1].liters - (SampleFlight.elapsedMinutes - 6) / 60 * Self.cruiseFlow }
    static let block = 80.0
    var enduranceMinutes: Double { max(0, block - phases[0].liters) / Self.cruiseFlow * 60 }
    var isLow: Bool { margin < 0 }

    /// Fuel remaining at each phase boundary, as (minutes after takeoff, liters).
    var profile: [(minute: Double, liters: Double)] {
        var minute = 0.0, left = block - phases[0].liters
        var out = [(minute, left)]
        for p in phases.dropFirst() {
            minute += p.minutes
            left -= p.liters
            out.append((minute, left))
        }
        return out.map { (minute: $0.0, liters: $0.1) }
    }
}
