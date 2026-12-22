import XCTest
@testable import FlightCore

final class AttitudeTests: XCTestCase {
    func testUprightDevice() throws {
        // Portrait, screen facing the pilot: gravity along -y.
        let r = try XCTUnwrap(AttitudeReference(gravity: SIMD3(0, -1, 0)))
        let level = try XCTUnwrap(r.attitude(gravity: SIMD3(0, -1, 0)))
        XCTAssertEqual(level.pitch, 0, accuracy: 1e-9); XCTAssertEqual(level.bank, 0, accuracy: 1e-9)
        // Nose up: the back of the device tilts up, gravity moves toward the pilot (+z).
        let up = try XCTUnwrap(r.attitude(gravity: SIMD3(0, -cos(0.2), sin(0.2))))
        XCTAssertEqual(up.pitch, 0.2 * 180 / .pi, accuracy: 1e-6)
        // Right wing down: gravity moves toward the right screen edge (+x).
        let right = try XCTUnwrap(r.attitude(gravity: SIMD3(sin(0.3), -cos(0.3), 0)))
        XCTAssertEqual(right.bank, 0.3 * 180 / .pi, accuracy: 1e-6)
    }

    func testFlatDeviceUsesScreenUp() throws {
        let r = try XCTUnwrap(AttitudeReference(gravity: SIMD3(0, 0, -1), screenUp: SIMD3(1, 0, 0)))
        // Forward is +x; nose up means gravity moves toward the tail (-x).
        XCTAssertEqual(try XCTUnwrap(r.attitude(gravity: SIMD3(-sin(0.1), 0, -cos(0.1)))).pitch, 0.1 * 180 / .pi, accuracy: 1e-6)
        // Right is -y.
        XCTAssertEqual(try XCTUnwrap(r.attitude(gravity: SIMD3(0, -sin(0.1), -cos(0.1)))).bank, 0.1 * 180 / .pi, accuracy: 1e-6)
    }

    func testMonitorFlagsDrift() {
        func run(turn: Double, bank: Double) -> Bool {
            var m = AttitudeMonitor(), ok = true
            for i in 0..<20 {
                ok = m.isPlausible(fix: Fix(time: Date(timeIntervalSince1970: Double(i)), coordinate: Coordinate(48, 9), altitudeFt: 3000, groundSpeed: 110,
                                            track: Geo.normalize(Double(i) * turn), horizontalAccuracyM: 5, verticalAccuracyM: 5), bank: bank)
            }
            return ok
        }
        XCTAssertTrue(run(turn: 3, bank: 17)); XCTAssertFalse(run(turn: 3, bank: -5)); XCTAssertFalse(run(turn: 0, bank: 25)); XCTAssertTrue(run(turn: 0, bank: 2))
    }

    private let up = SIMD3<Double>(0, 1, 0)
    /// Upright device: gravity with this bank and mounting pitch, in degrees.
    private func gravity(bank: Double, tilt: Double = 0) -> SIMD3<Double> {
        let b = bank * .pi / 180, t = tilt * .pi / 180
        return SIMD3(sin(b) * cos(t), -cos(b) * cos(t), sin(t))
    }

    /// Ten samples and one GPS position per second. Returns the last attitude.
    private func run(_ level: inout AutoLevel, from start: Int, seconds: Int, speed: Double, turn: Double, bank: Double, tilt: Double = 0, climb: Double = 0) -> Attitude? {
        var out: Attitude?
        for i in 0..<seconds * 10 {
            let t = Date(timeIntervalSince1970: Double(start) + Double(i) / 10)
            if i % 10 == 0 {
                level.update(fix: Fix(time: t, coordinate: Coordinate(48, 9), altitudeFt: 3000, groundSpeed: speed, track: Geo.normalize(Double(start + i / 10) * turn),
                                      horizontalAccuracyM: 5, verticalAccuracyM: 5), verticalSpeed: climb)
            }
            out = level.update(gravity: gravity(bank: bank, tilt: tilt), screenUp: up, time: t)
        }
        return out
    }

    func testLevelsItselfOnTheGround() throws {
        var l = AutoLevel()
        XCTAssertNil(l.update(gravity: gravity(bank: 4, tilt: 20), screenUp: up, time: Date(timeIntervalSince1970: 0)))
        let first = try XCTUnwrap(run(&l, from: 1, seconds: 2, speed: 0, turn: 0, bank: 4, tilt: 20))
        XCTAssertEqual(first.bank, 0, accuracy: 0.1); XCTAssertEqual(first.pitch, 0, accuracy: 0.1)
        // Moving the mount is picked up as well.
        let moved = try XCTUnwrap(run(&l, from: 3, seconds: 12, speed: 0, turn: 0, bank: -30, tilt: 10))
        XCTAssertEqual(moved.bank, 0, accuracy: 3.1); XCTAssertEqual(moved.pitch, 0, accuracy: 3.1)
    }

    func testTurnAndClimbNeverBecomeLevel() throws {
        var l = AutoLevel()
        _ = run(&l, from: 0, seconds: 3, speed: 0, turn: 0, bank: 0)
        let turning = try XCTUnwrap(run(&l, from: 3, seconds: 120, speed: 110, turn: 3, bank: 17))
        XCTAssertEqual(turning.bank, 17, accuracy: 0.1)
        let climbing = try XCTUnwrap(run(&l, from: 200, seconds: 120, speed: 80, turn: 0, bank: 0, tilt: 8, climb: 700))
        XCTAssertEqual(climbing.pitch, 8, accuracy: 0.1)
        // Opened in a turn: no attitude until the aircraft flies straight.
        var late = AutoLevel()
        XCTAssertNil(run(&late, from: 0, seconds: 60, speed: 110, turn: 3, bank: 17))
        XCTAssertEqual(try XCTUnwrap(run(&late, from: 60, seconds: 20, speed: 110, turn: 0, bank: 2)).bank, 0, accuracy: 3)
    }

    func testOpenedInAClimb() throws {
        // Nose 6 degrees up with the mount tilted by 20 degrees, 90 kt and 950 fpm.
        var l = AutoLevel()
        let a = try XCTUnwrap(run(&l, from: 0, seconds: 20, speed: 90, turn: 0, bank: 0, tilt: 26, climb: 950))
        XCTAssertEqual(a.pitch, 5.9, accuracy: 0.3); XCTAssertEqual(a.bank, 0, accuracy: 0.1)
        // Level off: the mount angle was right.
        XCTAssertEqual(try XCTUnwrap(run(&l, from: 20, seconds: 5, speed: 90, turn: 0, bank: 0, tilt: 20)).pitch, 0, accuracy: 0.6)
    }

    /// Two minutes of standard rate turn while the sensors slowly creep back to level.
    func testBankStaysRightInALongTurn() {
        var f = BankFusion(), worst = 0.0, plain = 0.0, m = AttitudeMonitor(), ok = true
        for i in 0..<240 * 10 {
            let t = Double(i) / 10, date = Date(timeIntervalSince1970: t), isTurning = t >= 20 && t < 140
            if i % 10 == 0 {
                let fix = Fix(time: date, coordinate: Coordinate(48, 9), altitudeFt: 3000, groundSpeed: 110, track: Geo.normalize(3 * max(0, min(120, t - 20))),
                              horizontalAccuracyM: 5, verticalAccuracyM: 5)
                f.update(fix: fix)
                ok = m.isPlausible(fix: fix, bank: plain) && ok
            }
            let real = isTurning ? 16.5 : 0
            let sensor = isTurning ? real * exp(-(t - 20) / 30) : t >= 140 ? -16.5 * (1 - exp(-120.0 / 30)) * exp(-(t - 140) / 30) : 0
            plain = f.bank(sensor: sensor, at: date)
            worst = max(worst, abs(plain - real))
        }
        XCTAssertLessThan(worst, 8); XCTAssertEqual(plain, 0, accuracy: 1); XCTAssertTrue(ok)
    }

    func testBankWithoutGPSIsTheSensor() {
        var f = BankFusion()
        for i in 0..<50 { XCTAssertEqual(f.bank(sensor: 12, at: Date(timeIntervalSince1970: Double(i) / 10)), 12) }
    }

    func testStraightFlightRemovesDriftAndMovedMount() throws {
        var l = AutoLevel()
        _ = run(&l, from: 0, seconds: 3, speed: 0, turn: 0, bank: 0)
        XCTAssertEqual(try XCTUnwrap(run(&l, from: 3, seconds: 8, speed: 110, turn: 0, bank: 5)).bank, 5, accuracy: 1)
        XCTAssertEqual(try XCTUnwrap(run(&l, from: 11, seconds: 150, speed: 110, turn: 0, bank: 5)).bank, 0, accuracy: 0.3)
        XCTAssertEqual(try XCTUnwrap(run(&l, from: 161, seconds: 60, speed: 110, turn: 0, bank: 25)).bank, 0, accuracy: 1.5)
    }

    func testSimulatorFollowsPlan() throws {
        var p = FlightPlan(departureTime: Date(timeIntervalSince1970: 0))
        p.waypoints = [(0.0, 0.0, 500.0), (0, 1, 0), (1, 1, 1000)].map { Waypoint(kind: .map, ident: "P", coordinate: Coordinate($0.0, $0.1), elevationFt: $0.2) }
        p.cruiseAltitudeFt = 5000; p.blockFuel = 100
        let r = try PlanCalculator.compute(p, aircraft: sampleAircraft()), s = FlightSimulator(plan: p, result: r)
        XCTAssertEqual(s.altitude(at: 0), 500); XCTAssertEqual(s.altitude(at: r.minutes / 2), 5000); XCTAssertEqual(s.altitude(at: r.minutes), 1000, accuracy: 1e-6)
        let end = try XCTUnwrap(s.fix(at: r.minutes, start: p.departureTime))
        XCTAssertEqual(Geo.distance(end.coordinate, Coordinate(1, 1)), 0, accuracy: 0.01)
        XCTAssertLessThan(s.attitude(at: r.legs[0].endMinute + 0.2).bank, -5) // left turn north
    }
}
