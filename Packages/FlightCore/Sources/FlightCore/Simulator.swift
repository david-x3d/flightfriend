import Foundation

/// Flies a computed plan. The app always labels this position as simulated.
public struct FlightSimulator: Sendable {
    public let plan: FlightPlan
    public let result: PlanResult
    private let climbMinutes, descentMinutes: Double

    public init(plan: FlightPlan, result: PlanResult) {
        self.plan = plan
        self.result = result
        climbMinutes = result.phases.first { $0.kind == .climb }?.minutes ?? 0
        descentMinutes = result.phases.first { $0.kind == .descent }?.minutes ?? 0
    }

    public var duration: Double { result.minutes }

    public func altitude(at minute: Double) -> Double {
        let from = plan.waypoints.first?.elevationFt ?? 0, to = plan.waypoints.last?.elevationFt ?? 0, top = result.topAltitudeFt
        if climbMinutes > 0, minute < climbMinutes { return from + (top - from) * max(0, minute) / climbMinutes }
        let left = result.minutes - minute
        if descentMinutes > 0, left < descentMinutes { return to + (top - to) * max(0, left) / descentMinutes }
        return top
    }

    public func fix(at minute: Double, start: Date) -> Fix? {
        guard let index = result.legs.firstIndex(where: { minute < $0.endMinute }) ?? result.legs.indices.last else { return nil }
        let leg = result.legs[index], begin = leg.endMinute - leg.minutes
        let along = leg.distance * min(1, max(0, (minute - begin) / max(leg.minutes, 0.001)))
        let a = leg.from.coordinate, b = leg.to.coordinate
        let position = Geo.destination(a, bearing: Geo.bearing(a, b), distance: along)
        var track = Geo.distance(position, b) > 0.05 ? Geo.bearing(position, b) : leg.trueCourse
        // Blend the course over the first half minute of a leg so turns are not instant.
        if index > 0, minute - begin < 0.5 {
            let before = result.legs[index - 1].trueCourse
            track = Geo.normalize(before + Geo.difference(track, before) * max(0, minute - begin) / 0.5)
        }
        return Fix(time: start.addingTimeInterval(minute * 60), coordinate: position, altitudeFt: altitude(at: minute),
                   groundSpeed: leg.groundSpeed, track: track, horizontalAccuracyM: 5, verticalAccuracyM: 8)
    }

    public func attitude(at minute: Double) -> Attitude {
        guard let a = fix(at: minute - 0.02, start: plan.departureTime), let b = fix(at: minute + 0.02, start: plan.departureTime),
              let speed = b.groundSpeed else { return Attitude(pitch: 0, bank: 0) }
        let rate = Geo.difference(b.track ?? 0, a.track ?? 0) / 2.4
        let bank = atan(rate * .pi / 180 * speed * 0.514444 / 9.80665) * 180 / .pi
        let path = atan2((b.altitudeFt - a.altitudeFt) / 2.4, speed * 1.68781) * 180 / .pi
        return Attitude(pitch: path + 2, bank: max(-30, min(30, bank)))
    }
}
