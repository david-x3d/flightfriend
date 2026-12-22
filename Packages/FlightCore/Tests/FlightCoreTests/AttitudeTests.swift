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
