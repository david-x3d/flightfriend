import Foundation

public struct Attitude: Hashable, Sendable {
    /// Degrees, nose up positive.
    public var pitch: Double
    /// Degrees, right wing down positive.
    public var bank: Double
    public init(pitch: Double, bank: Double) { self.pitch = pitch; self.bank = bank }
}

/// Turns the gravity vector of a mounted device into pitch and bank relative to a level reference.
public struct AttitudeReference: Codable, Hashable, Sendable {
    let down, forward, right: SIMD3<Double>

    private static func dot(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { (a * b).sum() }
    private static func unit(_ v: SIMD3<Double>) -> SIMD3<Double>? {
        let l = dot(v, v).squareRoot()
        return l > 0.1 ? v / l : nil
    }

    /// `gravity` is in device axes while the aircraft is level. `screenUp` points to the top
    /// edge of the interface and is only needed when the device lies flat.
    /// `pitch` is the present pitch of the aircraft in degrees, zero in level flight.
    public init?(gravity: SIMD3<Double>, screenUp: SIMD3<Double> = SIMD3(0, 1, 0), pitch: Double) {
        guard let now = AttitudeReference(gravity: gravity, screenUp: screenUp) else { return nil }
        let p = pitch * .pi / 180
        self.init(gravity: now.down * cos(p) + now.forward * sin(p), screenUp: screenUp)
    }

    public init?(gravity: SIMD3<Double>, screenUp: SIMD3<Double> = SIMD3(0, 1, 0)) {
        guard let down = Self.unit(gravity) else { return nil }
        let look = SIMD3<Double>(0, 0, -1)
        let flat = abs(Self.dot(look, down)) > 0.8
        let axis = flat ? screenUp : look
        guard let forward = Self.unit(axis - down * Self.dot(axis, down)) else { return nil }
        let up = -down
        self.down = down
        self.forward = forward
        right = SIMD3(forward.y * up.z - forward.z * up.y, forward.z * up.x - forward.x * up.z, forward.x * up.y - forward.y * up.x)
    }

    public func attitude(gravity: SIMD3<Double>) -> Attitude? {
        guard let d = Self.unit(gravity) else { return nil }
        let pitch = -asin(max(-1, min(1, Self.dot(d, forward)))) * 180 / .pi
        return Attitude(pitch: pitch, bank: atan2(Self.dot(d, right), Self.dot(d, down)) * 180 / .pi)
    }
}

/// Inertial sensors in a phone drift in long turns. This compares the bank angle with the
/// one a coordinated turn needs at the measured GPS turn rate.
public struct AttitudeMonitor: Sendable {
    private var last: Fix?
    private var turnRate = 0.0
    private var disagreeingSince: Date?
    public init() {}

    /// False once sensors and GPS have disagreed for five seconds.
    public mutating func isPlausible(fix: Fix, bank: Double) -> Bool {
        defer { last = fix }
        guard let speed = fix.groundSpeed, speed > 40, let track = fix.track, let last, let before = last.track else {
            disagreeingSince = nil
            return true
        }
        let dt = fix.time.timeIntervalSince(last.time)
        guard dt > 0, dt < 5 else { disagreeingSince = nil; return true }
        turnRate += (Geo.difference(track, before) / dt - turnRate) * 0.5
        let expected = atan(turnRate * .pi / 180 * speed * 0.514444 / 9.80665) * 180 / .pi
        guard abs(expected - bank) > 15 else { disagreeingSince = nil; return true }
        let since = disagreeingSince ?? fix.time
        disagreeingSince = since
        return fix.time.timeIntervalSince(since) < 5
    }
}
