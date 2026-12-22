import Foundation

/// Finds the level reference of a mounted device without any action by the pilot.
///
/// On the ground a steady device is level. In flight only GPS can tell: on a straight track at constant
/// altitude the wings are level, so the reference moves there, slowly for sensor drift and at once when
/// the device has been moved. A steady turn never becomes the reference.
public struct AutoLevel: Sendable {
    public private(set) var reference: AttitudeReference?
    private var mean: SIMD3<Double>?
    private var screenUp = SIMD3<Double>(0, 1, 0)
    private var lastSample: Date?
    private var steadySince: Date?
    private var lastFix: Fix?
    private var turnRate = 0.0
    private var straightSince: Date?
    /// Straight, but maybe climbing or descending.
    private var steadyTrackSince: Date?
    private var pathAngle = 0.0
    /// The reference moves to a new mounting position within about a second, a jump would look like a fault.
    private var isRealigning = false

    public init() {}

    public mutating func update(fix: Fix, verticalSpeed: Double?) {
        defer { lastFix = fix }
        guard let last = lastFix, let track = fix.track, let before = last.track else { straightSince = nil; steadyTrackSince = nil; return }
        let dt = fix.time.timeIntervalSince(last.time)
        guard dt > 0, dt < 5 else {
            if dt != 0 { straightSince = nil; steadyTrackSince = nil; turnRate = 0 }
            return
        }
        turnRate += (Geo.difference(track, before) / dt - turnRate) * 0.5
        steadyTrackSince = abs(turnRate) < 1 && verticalSpeed != nil ? steadyTrackSince ?? fix.time : nil
        pathAngle = atan2((verticalSpeed ?? 0) / 60, max(1, fix.groundSpeed ?? 0) * 1.68781) * 180 / .pi
        if abs(turnRate) < 1, abs(verticalSpeed ?? .infinity) < 250 { straightSince = straightSince ?? fix.time } else { straightSince = nil }
    }

    /// `gravity` is in device axes, `screenUp` points to the top edge of the interface.
    public mutating func update(gravity: SIMD3<Double>, screenUp: SIMD3<Double>, time: Date) -> Attitude? {
        if screenUp != self.screenUp { self = AutoLevel(keeping: self, screenUp: screenUp) }
        let dt = lastSample.map { time.timeIntervalSince($0) } ?? 0
        lastSample = time
        guard let old = mean, dt >= 0, dt < 1 else {
            // The first sample, or the view was closed for a while. The mount may have moved since.
            mean = gravity
            steadySince = time
            return reference?.attitude(gravity: gravity)
        }
        let flying = isFlying(time), new = old + (gravity - old) * min(1, dt)
        mean = new
        if Self.angle(gravity, new) > (flying ? 5 : 2) { steadySince = nil } else { steadySince = steadySince ?? time }

        let steady = steadySince.map { time.timeIntervalSince($0) } ?? 0
        let offset = reference.map { Self.angle($0.down, new) } ?? .infinity
        if flying {
            if steady >= 3, let since = straightSince, time.timeIntervalSince(since) >= 5 {
                if offset > 8 { isRealigning = true }
                else if !isRealigning, let down = reference?.down { reference = AttitudeReference(gravity: down + (new - down) * dt / 30, screenUp: screenUp) }
            }
            // Opened in a climb: the wings are level and the nose points about along the flight path.
            else if reference == nil, steady >= 3, let since = steadyTrackSince, time.timeIntervalSince(since) >= 5 {
                reference = AttitudeReference(gravity: new, screenUp: screenUp, pitch: pathAngle)
            }
        } else if steady >= (reference == nil ? 0.5 : 1.5), offset > 3 {
            isRealigning = true
        }
        if steadySince == nil { isRealigning = false }
        if isRealigning {
            if let down = reference?.down, offset > 0.2 { reference = AttitudeReference(gravity: down + (new - down) * min(1, dt * 3), screenUp: screenUp) }
            else { reference = AttitudeReference(gravity: new, screenUp: screenUp); isRealigning = false }
        }
        return reference?.attitude(gravity: gravity)
    }

    private init(keeping old: AutoLevel, screenUp: SIMD3<Double>) {
        self.screenUp = screenUp
        lastFix = old.lastFix; turnRate = old.turnRate; straightSince = old.straightSince
        steadyTrackSince = old.steadyTrackSince; pathAngle = old.pathAngle
    }

    private func isFlying(_ time: Date) -> Bool {
        guard let f = lastFix, let speed = f.groundSpeed else { return false }
        return speed > 25 && time.timeIntervalSince(f.time) < 10
    }

    private static func angle(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double {
        let l = ((a * a).sum() * (b * b).sum()).squareRoot()
        return l > 0 ? acos(max(-1, min(1, (a * b).sum() / l))) * 180 / .pi : 180
    }
}
