import Foundation

public enum MassUnit: String, Codable, CaseIterable, Sendable {
    case kilograms = "KG", pounds = "LB"
    public var label: String { rawValue.lowercased() }
    public func fromKilograms(_ kg: Double) -> Double { self == .kilograms ? kg : kg / 0.45359237 }
}

/// Weighing data from the flight manual. Optional block in the aircraft file.
public struct WeightBalance: Codable, Hashable, Sendable {
    public struct Station: Codable, Hashable, Identifiable, Sendable {
        public var id = UUID()
        public var name = ""
        public var arm = 0.0
        /// Zero means no limit is given.
        public var maximum = 0.0
        public init(name: String = "", arm: Double = 0, maximum: Double = 0) { self.name = name; self.arm = arm; self.maximum = maximum }
        enum CodingKeys: String, CodingKey { case name, arm = "hebel", maximum = "max" }
        public static func == (a: Self, b: Self) -> Bool { a.name == b.name && a.arm == b.arm && a.maximum == b.maximum }
        public func hash(into h: inout Hasher) { h.combine(name); h.combine(arm); h.combine(maximum) }
    }
    /// Corner of the permitted range.
    public struct Corner: Codable, Hashable, Identifiable, Sendable {
        public var id = UUID()
        public var arm = 0.0, mass = 0.0
        public init(arm: Double = 0, mass: Double = 0) { self.arm = arm; self.mass = mass }
        enum CodingKeys: String, CodingKey { case arm = "hebel", mass = "masse" }
        public static func == (a: Self, b: Self) -> Bool { a.arm == b.arm && a.mass == b.mass }
        public func hash(into h: inout Hasher) { h.combine(arm); h.combine(mass) }
    }
    public static let armUnits = ["M", "MM", "CM", "IN"]

    public var massUnit = MassUnit.kilograms
    public var armUnit = "M"
    public var emptyMass = 0.0, emptyArm = 0.0
    public var maxTakeoffMass = 0.0
    /// Zero means the same as takeoff.
    public var maxLandingMass = 0.0
    public var fuelArm = 0.0
    /// Kilograms per litre. 0.72 is usual for AVGAS, 0.80 for Jet A-1.
    public var fuelDensity = 0.72
    public var stations: [Station] = []
    public var envelope: [Corner] = []
    public init() {}

    enum CodingKeys: String, CodingKey {
        case massUnit = "einheit_masse", armUnit = "einheit_hebel", emptyMass = "leermasse", emptyArm = "leermasse_hebel"
        case maxTakeoffMass = "max_startmasse", maxLandingMass = "max_landemasse", fuelArm = "fuel_hebel", fuelDensity = "fuel_dichte_kg_l"
        case stations = "stationen", envelope = "grenzen"
    }

    public var isComplete: Bool { emptyMass > 0 && maxTakeoffMass > emptyMass && fuelDensity > 0 && envelope.count >= 3 && stations.allSatisfy { !$0.name.isEmpty } }

    // MARK: Calculation

    public struct Point: Hashable, Sendable {
        public let mass, arm: Double
        public let isInside: Bool
    }
    public enum Problem: Hashable, Sendable {
        case takeoffMass(over: Double), landingMass(over: Double), stationOver(name: String, over: Double)
        case balance(Phase), balanceEnRoute
    }
    public enum Phase: String, CaseIterable, Sendable { case zeroFuel, takeoff, landing }
    public struct Result: Hashable, Sendable {
        public let points: [Phase: Point]
        public let problems: [Problem]
        public var isPermitted: Bool { problems.isEmpty }
    }

    /// Loads belong to the stations by position. Fuel amounts are at takeoff and landing in `fuelUnit`.
    public func compute(loads: [Double], takeoffFuel: Double, landingFuel: Double, fuelUnit: FuelUnit) -> Result {
        func fuelMass(_ volume: Double) -> Double { massUnit.fromKilograms(fuelUnit.convert(max(0, volume), to: .liters) * fuelDensity) }
        var mass = emptyMass, moment = emptyMass * emptyArm, problems: [Problem] = []
        for (station, load) in zip(stations, loads) {
            mass += load
            moment += load * station.arm
            if station.maximum > 0, load > station.maximum { problems.append(.stationOver(name: station.name, over: load - station.maximum)) }
        }
        func point(_ fuel: Double) -> Point {
            let total = mass + fuel, arm = (moment + fuel * fuelArm) / max(total, 0.001)
            return Point(mass: total, arm: arm, isInside: contains(arm: arm, mass: total))
        }
        let points: [Phase: Point] = [.zeroFuel: point(0), .takeoff: point(fuelMass(takeoffFuel)), .landing: point(fuelMass(landingFuel))]
        if let m = points[.takeoff]?.mass, m > maxTakeoffMass { problems.append(.takeoffMass(over: m - maxTakeoffMass)) }
        let landingLimit = maxLandingMass > 0 ? maxLandingMass : maxTakeoffMass
        if let m = points[.landing]?.mass, m > landingLimit { problems.append(.landingMass(over: m - landingLimit)) }
        for phase in Phase.allCases where points[phase]?.isInside == false { problems.append(.balance(phase)) }
        // The path between takeoff and landing can leave a range with an inward corner although both ends are inside.
        let burned = max(0, takeoffFuel - landingFuel)
        if points[.takeoff]?.isInside == true, points[.landing]?.isInside == true,
           (1..<50).contains(where: { !point(fuelMass(landingFuel + burned * Double($0) / 50)).isInside }) { problems.append(.balanceEnRoute) }
        return Result(points: points, problems: problems)
    }

    /// Points on the edge are permitted.
    func contains(arm: Double, mass: Double) -> Bool {
        guard envelope.count >= 3 else { return false }
        var inside = false, j = envelope.count - 1
        for i in envelope.indices {
            let a = envelope[i], b = envelope[j]
            let dx = b.arm - a.arm, dy = b.mass - a.mass, length = (dx * dx + dy * dy).squareRoot()
            if length > 0 {
                let along = ((arm - a.arm) * dx + (mass - a.mass) * dy) / (length * length)
                let off = abs((arm - a.arm) * dy - (mass - a.mass) * dx) / length
                if off < 1e-6 * max(1, abs(mass)), (-1e-9...1 + 1e-9).contains(along) { return true }
            }
            if (a.mass > mass) != (b.mass > mass), arm < (b.arm - a.arm) * (mass - a.mass) / (b.mass - a.mass) + a.arm { inside.toggle() }
            j = i
        }
        return inside
    }
}
