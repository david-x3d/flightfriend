import Foundation

/// GPS reports once per second. This fills the gaps: it flies on along the last track and turn, and
/// fades out the difference to each new position instead of jumping there.
public struct ViewSmoother: Sendable {
    private var fix: Fix?
    private var verticalSpeed = 0.0
    /// Degrees per second, clockwise.
    private var turnRate = 0.0
    private var offset = Offset()
    private var offsetTime = Date.distantPast

    private struct Offset { var latitude = 0.0, longitude = 0.0, altitude = 0.0, speed = 0.0, track = 0.0 }

    /// Seconds after which about a third of a correction is left.
    private static let fade = 0.5
    /// Longest time without a new position that is filled.
    private static let reach = 3.0

    public init() {}

    public mutating func update(fix new: Fix, verticalSpeed: Double?, at now: Date) {
        let shown = self.fix(at: now)
        if let old = fix, let a = old.track, let b = new.track, (new.groundSpeed ?? 0) > 25 {
            let dt = new.time.timeIntervalSince(old.time)
            if dt > 0.2, dt < 5 { turnRate += (max(-8, min(8, Geo.difference(b, a) / dt)) - turnRate) * 0.6 }
        } else { turnRate = 0 }
        fix = new
        self.verticalSpeed = verticalSpeed ?? 0
        offset = Offset()
        offsetTime = now
        // A long way off is a new place and not an error to hide.
        guard let shown, let next = self.fix(at: now), Geo.distance(shown.coordinate, next.coordinate) < 0.5 else { return }
        offset.latitude = shown.coordinate.latitude - next.coordinate.latitude
        offset.longitude = Geo.difference(shown.coordinate.longitude, next.coordinate.longitude)
        offset.altitude = shown.altitudeFt - next.altitudeFt
        if let a = shown.groundSpeed, let b = next.groundSpeed { offset.speed = a - b }
        if let a = shown.track, let b = next.track { offset.track = Geo.difference(a, b) }
    }

    /// Nil before the first position.
    public func fix(at date: Date) -> Fix? {
        guard var f = fix else { return nil }
        let dt = min(Self.reach, max(0, date.timeIntervalSince(f.time)))
        let left = exp(-max(0, date.timeIntervalSince(offsetTime)) / Self.fade)
        if let speed = f.groundSpeed, let track = f.track {
            f.coordinate = Geo.destination(f.coordinate, bearing: Geo.normalize(track + turnRate * dt / 2), distance: speed * dt / 3600)
            f.track = Geo.normalize(track + turnRate * dt + offset.track * left)
        }
        f.coordinate = Coordinate(f.coordinate.latitude + offset.latitude * left, f.coordinate.longitude + offset.longitude * left)
        f.altitudeFt += verticalSpeed * dt / 60 + offset.altitude * left
        f.groundSpeed = f.groundSpeed.map { max(0, $0 + offset.speed * left) }
        return f
    }
}

/// Direction the device points to: the gyroscope reacts at once, the compass removes its drift.
public struct CompassHold: Sendable {
    /// Degrees in the reference of the compass, nil before its first value.
    public private(set) var heading: Double?
    public init() {}

    /// `rate` is clockwise seen from above, in degrees per second.
    public mutating func update(rate: Double, compass: Double?, dt: Double) {
        guard let old = heading, dt > 0, dt < 1 else { heading = compass; return }
        let turned = old + rate * dt
        heading = Geo.normalize(turned + (compass.map { Geo.difference($0, turned) } ?? 0) * min(1, dt / 2))
    }
}
