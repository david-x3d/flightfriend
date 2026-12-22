import Foundation

public struct Waypoint: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case airport, navaid, fix, reportingPoint, coordinate, radial, map }
    public var id = UUID()
    public var kind: Kind
    public var ident: String
    public var name: String
    public var coordinate: Coordinate
    public var elevationFt: Double?
    public var runway: String?

    public init(kind: Kind, ident: String, name: String = "", coordinate: Coordinate, elevationFt: Double? = nil, runway: String? = nil) {
        self.kind = kind; self.ident = ident; self.name = name
        self.coordinate = coordinate; self.elevationFt = elevationFt; self.runway = runway
    }
}

public struct FlightPlan: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var name = ""
    public var waypoints: [Waypoint] = []
    public var cruiseAltitudeFt = 3500.0
    /// Overrides the aircraft's cruise speed when set.
    public var cruiseTas: Double?
    public var windFrom = 0.0
    public var windSpeed = 0.0
    public var departureTime: Date
    public var blockFuel = 0.0
    /// Load at each station of the aircraft, in its mass unit. Optional so that older saved plans still open.
    public var loads: [Double]?

    public init(departureTime: Date = Date()) { self.departureTime = departureTime }

    public var isFlyable: Bool { waypoints.count >= 2 }
    public var title: String {
        if !name.isEmpty { return name }
        guard let a = waypoints.first?.ident else { return "" }
        return waypoints.count > 1 ? a + " – " + waypoints[waypoints.count - 1].ident : a
    }
}

public struct PlannedLeg: Hashable, Sendable {
    public let from: Waypoint, to: Waypoint
    public let distance, trueCourse, magneticCourse: Double
    public let windCorrection, magneticHeading, groundSpeed: Double
    public let minutes, fuel: Double
    /// Minutes after takeoff at the end of this leg.
    public let endMinute: Double
}

public struct FuelPhase: Hashable, Sendable {
    public enum Kind: String, Sendable { case taxi, climb, cruise, descent }
    public let kind: Kind
    public let minutes, fuel: Double
}

public struct PlanResult: Hashable, Sendable {
    public let legs: [PlannedLeg]
    public let phases: [FuelPhase]
    public let distance, minutes: Double
    public let used, reserve, landing: Double
    public let enduranceMinutes: Double
    /// Fuel remaining at each phase boundary, minutes after takeoff.
    public let profile: [(minute: Double, fuel: Double)]
    /// Cruise altitude actually reached; lower than planned on short flights.
    public let topAltitudeFt: Double

    public var required: Double { used + reserve }
    public var margin: Double { landing - reserve }
    public var isFuelSufficient: Bool { margin >= -0.0001 }

    public static func == (a: PlanResult, b: PlanResult) -> Bool { a.legs == b.legs && a.phases == b.phases && a.landing == b.landing }
    public func hash(into h: inout Hasher) { h.combine(legs); h.combine(phases) }
}

public enum PlanProblem: Error, Hashable, Sendable {
    case tooFewWaypoints, noSpeed, windTooStrong(ident: String), aboveCeiling
}

public enum PlanCalculator {
    /// Climb TAS from IAS, about two percent per thousand feet.
    static func trueAirspeed(ias: Double, altitudeFt: Double) -> Double { ias * (1 + 0.02 * altitudeFt / 1000) }

    public static func compute(_ plan: FlightPlan, aircraft: Aircraft) throws -> PlanResult {
        guard plan.waypoints.count >= 2 else { throw PlanProblem.tooFewWaypoints }
        let perf = aircraft.performance, tas = plan.cruiseTas ?? perf.cruiseTas
        guard tas > 0, perf.climb.rateFpm > 0, perf.descent.rateFpm > 0, perf.climb.iasKt > 0 else { throw PlanProblem.noSpeed }
        if perf.ceilingFt > 0 && plan.cruiseAltitudeFt > perf.ceilingFt { throw PlanProblem.aboveCeiling }

        struct Raw { let from: Waypoint, to: Waypoint; let distance, course, declination: Double; let cruise: WindSolution }
        var raws: [Raw] = []
        for (a, b) in zip(plan.waypoints, plan.waypoints.dropFirst()) {
            let d = Geo.distance(a.coordinate, b.coordinate), course = Geo.bearing(a.coordinate, b.coordinate)
            guard let wind = Wind.solve(course: course, tas: tas, windFrom: plan.windFrom, windSpeed: plan.windSpeed) else {
                throw PlanProblem.windTooStrong(ident: b.ident)
            }
            let variation = MagneticModel.declination(at: a.coordinate, altitudeFt: plan.cruiseAltitudeFt, date: plan.departureTime)
            raws.append(Raw(from: a, to: b, distance: d, course: course, declination: variation, cruise: wind))
        }
        let total = raws.reduce(0) { $0 + $1.distance }
        let depElevation = plan.waypoints[0].elevationFt ?? 0
        let destElevation = plan.waypoints[plan.waypoints.count - 1].elevationFt ?? 0

        /// Ground distance covered in `minutes`, walking legs forward or backward.
        func walk(minutes: Double, speed: Double, backward: Bool) -> Double? {
            var left = minutes / 60, covered = 0.0
            for leg in backward ? raws.reversed() : raws {
                guard let s = Wind.solve(course: leg.course, tas: speed, windFrom: plan.windFrom, windSpeed: plan.windSpeed) else { return nil }
                let need = leg.distance / s.groundSpeed
                if need >= left { return covered + left * s.groundSpeed }
                left -= need
                covered += leg.distance
            }
            return left > 1e-9 ? .infinity : covered
        }
        func profile(_ top: Double) -> (climbMin: Double, climbNM: Double, climbTas: Double, descentMin: Double, descentNM: Double)? {
            let up = max(0, top - depElevation) / perf.climb.rateFpm, down = max(0, top - destElevation) / perf.descent.rateFpm
            let climbTas = min(tas, trueAirspeed(ias: perf.climb.iasKt, altitudeFt: (top + depElevation) / 2))
            guard let a = walk(minutes: up, speed: climbTas, backward: false),
                  let b = walk(minutes: down, speed: tas, backward: true) else { return nil }
            return (up, a, climbTas, down, b)
        }
        var top = max(plan.cruiseAltitudeFt, depElevation, destElevation)
        guard var shape = profile(top) else { throw PlanProblem.windTooStrong(ident: raws[0].to.ident) }
        if shape.climbNM + shape.descentNM > total {
            // Too short to reach cruise: find the highest altitude that fits.
            var low = max(depElevation, destElevation), high = top
            for _ in 0..<40 {
                let mid = (low + high) / 2
                if let s = profile(mid), s.climbNM + s.descentNM <= total { low = mid } else { high = mid }
            }
            top = low
            shape = profile(top) ?? shape
        }
        let climbEnd = min(total, shape.climbNM), descentStart = max(climbEnd, total - shape.descentNM)

        var legs: [PlannedLeg] = [], position = 0.0, minute = 0.0
        var minutes: [FuelPhase.Kind: Double] = [:], burn: [FuelPhase.Kind: Double] = [:]
        for leg in raws {
            let end = position + leg.distance
            var legMinutes = 0.0, legFuel = 0.0
            func add(_ kind: FuelPhase.Kind, _ from: Double, _ to: Double, speed: Double, flow: Double) {
                let d = min(end, to) - max(position, from)
                guard d > 0 else { return }
                let gs = Wind.solve(course: leg.course, tas: speed, windFrom: plan.windFrom, windSpeed: plan.windSpeed)?.groundSpeed ?? leg.cruise.groundSpeed
                let t = d / gs * 60, f = t / 60 * flow
                legMinutes += t; legFuel += f
                minutes[kind, default: 0] += t; burn[kind, default: 0] += f
            }
            add(.climb, 0, climbEnd, speed: shape.climbTas, flow: perf.climb.flow)
            add(.cruise, climbEnd, descentStart, speed: tas, flow: perf.cruise.flow)
            add(.descent, descentStart, total, speed: tas, flow: perf.descent.flow)
            minute += legMinutes
            let magnetic = Geo.normalize(leg.course - leg.declination)
            legs.append(PlannedLeg(
                from: leg.from, to: leg.to, distance: leg.distance, trueCourse: leg.course, magneticCourse: magnetic,
                windCorrection: leg.cruise.correction, magneticHeading: Geo.normalize(magnetic + leg.cruise.correction),
                groundSpeed: legMinutes > 0 ? leg.distance / legMinutes * 60 : leg.cruise.groundSpeed,
                minutes: legMinutes, fuel: legFuel, endMinute: minute))
            position = end
        }

        var phases = [FuelPhase(kind: .taxi, minutes: 0, fuel: aircraft.fuel.taxi)]
        var left = plan.blockFuel - aircraft.fuel.taxi, clock = 0.0
        var points = [(minute: 0.0, fuel: left)]
        for kind in [FuelPhase.Kind.climb, .cruise, .descent] {
            let phase = FuelPhase(kind: kind, minutes: minutes[kind] ?? 0, fuel: burn[kind] ?? 0)
            phases.append(phase)
            clock += phase.minutes; left -= phase.fuel
            points.append((clock, left))
        }
        let used = phases.reduce(0) { $0 + $1.fuel }
        let flow = perf.cruise.flow
        return PlanResult(
            legs: legs, phases: phases, distance: total, minutes: minute, used: used,
            reserve: aircraft.fuel.reserveMinutes / 60 * flow, landing: plan.blockFuel - used,
            enduranceMinutes: flow > 0 ? max(0, plan.blockFuel - aircraft.fuel.taxi) / flow * 60 : 0,
            profile: points, topAltitudeFt: top)
    }
}
