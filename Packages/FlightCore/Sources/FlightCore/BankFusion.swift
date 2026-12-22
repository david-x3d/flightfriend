import Foundation

/// In a long coordinated turn the sensors take the force in the seat for "down" and slowly show level
/// wings. The turn rate from GPS gives the real bank angle, but late. Together they are fast and steady.
public struct BankFusion: Sendable {
    private var last: Fix?
    private var turnRate = 0.0
    private var correction = 0.0
    private var time: Date?
    public init() {}

    public mutating func update(fix: Fix) {
        defer { last = fix }
        guard let track = fix.track, let last, let before = last.track else { turnRate = 0; return }
        let dt = fix.time.timeIntervalSince(last.time)
        guard dt > 0, dt < 5 else { if dt != 0 { turnRate = 0 }; return }
        turnRate += (Geo.difference(track, before) / dt - turnRate) * 0.5
    }

    /// `sensor` is the bank angle from the sensors in degrees.
    public mutating func bank(sensor: Double, at now: Date) -> Double {
        let dt = time.map { now.timeIntervalSince($0) } ?? 0
        time = now
        guard dt > 0, dt < 1 else { return sensor + correction }
        if let last, let speed = last.groundSpeed, speed > 40, last.track != nil, now.timeIntervalSince(last.time) < 3 {
            let expected = atan(turnRate * .pi / 180 * speed * 0.514444 / 9.80665) * 180 / .pi
            correction += (max(-60, min(60, expected)) - sensor - correction) * dt / 10
        } else { correction -= correction * min(1, dt / 3) }
        return sensor + correction
    }
}
