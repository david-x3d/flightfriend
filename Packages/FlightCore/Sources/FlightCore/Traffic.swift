import Foundation

/// Another aircraft as the pilot needs to see it.
public struct Traffic: Hashable, Identifiable, Sendable {
    public enum Threat: Int, Comparable, Sendable {
        case none, near, close
        public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }
    public var target: GDL90.Target
    public var seen: Date
    public var distanceNM: Double?
    public var bearing: Double?
    /// Positive when the other aircraft is higher.
    public var relativeAltitudeFt: Double?
    public var threat = Threat.none

    public var id: UInt64 { Traffic.key(target) }
    static func key(_ t: GDL90.Target) -> UInt64 { UInt64(t.addressType) << 32 | UInt64(t.address) }

    /// "+05" is 500 ft above, with an arrow when climbing or descending faster than 500 fpm.
    public var altitudeLabel: String {
        guard let r = relativeAltitudeFt else { return "" }
        let hundreds = Int((r / 100).rounded())
        let arrow = target.verticalSpeed.map { $0 >= 500 ? "↑" : $0 <= -500 ? "↓" : "" } ?? ""
        return (hundreds < 0 ? "−" : "+") + String(format: "%02d", abs(hundreds)) + arrow
    }
}

/// Keeps the targets of a receiver and compares them with the own aircraft.
public struct TrafficPicture: Sendable {
    /// Targets disappear when nothing was heard for this long. An old position is worse than none.
    public static let timeout = 20.0
    private var targets: [UInt64: (target: GDL90.Target, seen: Date)] = [:]
    public init() {}

    public mutating func update(_ t: GDL90.Target, at time: Date) {
        guard t.hasPosition else { return }
        targets[Traffic.key(t)] = (t, time)
    }

    public mutating func removeAll() { targets.removeAll() }

    /// `ownAddress` hides the echo of the own transponder.
    /// `pressureAltitudeFt` is the own altitude in the same reference as the targets. GPS altitude can be off by
    /// more than a thousand feet from it, so without one there is no relative altitude.
    public mutating func traffic(around own: Coordinate?, pressureAltitudeFt: Double?, ownAddress: UInt32?, now: Date) -> [Traffic] {
        targets = targets.filter { now.timeIntervalSince($0.value.seen) <= Self.timeout }
        return targets.values.compactMap { target, seen in
            if let ownAddress, target.addressType == 0, target.address == ownAddress { return nil }
            var t = Traffic(target: target, seen: seen)
            if let own { t.distanceNM = Geo.distance(own, target.coordinate); t.bearing = Geo.bearing(own, target.coordinate) }
            if let pressureAltitudeFt, let other = target.pressureAltitudeFt { t.relativeAltitudeFt = other - pressureAltitudeFt }
            t.threat = Self.threat(t)
            return t
        }
        .sorted { ($1.threat, $0.distanceNM ?? .infinity, $0.id) < ($0.threat, $1.distanceNM ?? .infinity, $1.id) }
    }

    /// Unknown altitude counts as the same altitude.
    static func threat(_ t: Traffic) -> Traffic.Threat {
        guard t.target.isAirborne, let d = t.distanceNM else { return .none }
        let height = abs(t.relativeAltitudeFt ?? 0)
        if d <= 1 && height <= 500 || t.target.isAlerted && d <= 3 && height <= 1200 { return .close }
        return d <= 3 && height <= 1000 ? .near : .none
    }
}

public extension Aircraft.Identity {
    /// Mode S address as a number, nil when missing or malformed.
    var modeSAddress: UInt32? { modeS.count == 6 ? UInt32(modeS, radix: 16) : nil }
}
