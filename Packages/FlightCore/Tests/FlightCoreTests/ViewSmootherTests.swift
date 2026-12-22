import XCTest
@testable import FlightCore

final class ViewSmootherTests: XCTestCase {
    private func time(_ s: Double) -> Date { Date(timeIntervalSince1970: s) }

    /// One noisy position per second, a third of a second late, drawn at 60 frames per second.
    func testMotionBetweenPositionsIsSmooth() throws {
        var s = ViewSmoother()
        let start = Coordinate(48, 9), speed = 110.0, perFrame = speed / 3600 / 60
        var last: Fix?, worstStep = 0.0, worstTurn = 0.0, worstClimb = 0.0
        for frame in 0..<60 * 20 {
            let t = Double(frame) / 60
            if frame % 60 == 20 {
                let at = t - 1.0 / 3, noise = frame % 120 == 20 ? 0.002 : -0.002
                s.update(fix: Fix(time: time(at), coordinate: Geo.destination(start, bearing: 90, distance: speed * at / 3600 + noise), altitudeFt: 3000 + noise * 5000,
                                  groundSpeed: speed, track: 90 + noise * 1000, horizontalAccuracyM: 5, verticalAccuracyM: 5), verticalSpeed: 0, at: time(t))
            }
            guard let f = s.fix(at: time(t)) else { continue }
            if let last, t > 5 {
                worstStep = max(worstStep, abs(Geo.distance(last.coordinate, f.coordinate) - perFrame) / perFrame)
                worstTurn = max(worstTurn, abs(Geo.difference(f.track!, last.track!)))
                worstClimb = max(worstClimb, abs(f.altitudeFt - last.altitudeFt))
            }
            last = f
        }
        XCTAssertLessThan(worstStep, 0.5); XCTAssertLessThan(worstTurn, 0.3); XCTAssertLessThan(worstClimb, 1)
        let end = Geo.destination(start, bearing: 90, distance: speed * 20 / 3600)
        XCTAssertLessThan(Geo.distance(try XCTUnwrap(last).coordinate, end), 0.01)
    }

    func testFollowsTurnAndStopsWithoutNewPositions() throws {
        var s = ViewSmoother()
        XCTAssertNil(s.fix(at: time(0)))
        for i in 0..<10 {
            s.update(fix: Fix(time: time(Double(i)), coordinate: Coordinate(48, 9), altitudeFt: 3000, groundSpeed: 100, track: Geo.normalize(350 + Double(i) * 3),
                              horizontalAccuracyM: 5, verticalAccuracyM: 5), verticalSpeed: 600, at: time(Double(i)))
        }
        // 17 degrees at the last position, then on with 3 degrees per second.
        XCTAssertEqual(try XCTUnwrap(s.fix(at: time(10))?.track), 20, accuracy: 0.3)
        XCTAssertEqual(try XCTUnwrap(s.fix(at: time(10.5))).altitudeFt, 3015, accuracy: 3)
        let held = try XCTUnwrap(s.fix(at: time(60)))
        XCTAssertEqual(held.altitudeFt, 3030, accuracy: 0.1); XCTAssertEqual(try XCTUnwrap(held.track), 26, accuracy: 0.3)
    }

    func testNewPlaceIsShownAtOnceAndStandingStillStays() throws {
        var s = ViewSmoother()
        func still(_ t: Double, _ c: Coordinate) -> Fix {
            Fix(time: time(t), coordinate: c, altitudeFt: 1000, groundSpeed: nil, track: nil, horizontalAccuracyM: 5, verticalAccuracyM: 5)
        }
        s.update(fix: still(0, Coordinate(48, 9)), verticalSpeed: nil, at: time(0))
        XCTAssertEqual(s.fix(at: time(2)), still(0, Coordinate(48, 9)))
        s.update(fix: still(3, Coordinate(47, 11)), verticalSpeed: nil, at: time(3))
        XCTAssertEqual(s.fix(at: time(3))?.coordinate, Coordinate(47, 11))
    }

    func testCompassHold() throws {
        var h = CompassHold()
        h.update(rate: 50, compass: nil, dt: 0.02); XCTAssertNil(h.heading)
        h.update(rate: 0, compass: 350, dt: 0.02); XCTAssertEqual(h.heading, 350)
        // The gyroscope turns the view at once, also through north.
        for _ in 0..<50 { h.update(rate: 20, compass: nil, dt: 0.02) }
        XCTAssertEqual(try XCTUnwrap(h.heading), 10, accuracy: 0.01)
        for _ in 0..<1000 { h.update(rate: 0.1, compass: 40, dt: 0.02) }
        XCTAssertEqual(try XCTUnwrap(h.heading), 40, accuracy: 0.5)
    }
}
