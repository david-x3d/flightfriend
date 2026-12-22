import XCTest
@testable import FlightCore

final class StandardLoadsTests: XCTestCase {
    private let expected: [Double] = [5040, 5040, 5040, 1000, 800, 500, 0]
    private var aircraft: Aircraft {
        var a = Aircraft(), b = WeightBalance()
        a.identity.registration = StandardLoads.registration
        b.emptyMass = 42200; b.emptyArm = 19.06; b.maxTakeoffMass = 77000; b.maxLandingMass = 64500
        b.fuelArm = 18.55; b.fuelDensity = 0.785
        b.stations = [
            .init(name: "Kabine vorne (Reihe 1-10)", arm: 12.28), .init(name: "Kabine Mitte (Reihe 11-20)", arm: 19.869), .init(name: "Kabine hinten (Reihe 21-30)", arm: 27.2),
            .init(name: "Gepäck 1 (vorne)", arm: 12.43, maximum: 3402), .init(name: "Gepäck 3 (hinten)", arm: 22.86, maximum: 2426),
            .init(name: "Gepäck 4 (hinten)", arm: 26.26, maximum: 2110), .init(name: "Gepäck 5 (ganz hinten)", arm: 29.33, maximum: 1497),
        ]
        b.envelope = [.init(arm: 18.514, mass: 40000), .init(arm: 18.514, mass: 73500), .init(arm: 18.907, mass: 77000), .init(arm: 19.17, mass: 77000), .init(arm: 19.354, mass: 62500), .init(arm: 19.214, mass: 40000)]
        a.balance = b
        a.fuel.taxi = 250
        return a
    }

    func testMassAndBalance() throws {
        let r = try XCTUnwrap(aircraft.balance).compute(loads: try XCTUnwrap(StandardLoads.loads(for: aircraft)), takeoffFuel: 17500 - 250, landingFuel: 6000, fuelUnit: .liters)
        let empty = try XCTUnwrap(r.points[.zeroFuel]), takeoff = try XCTUnwrap(r.points[.takeoff])
        print("RESULT", empty, takeoff, r.problems)
        XCTAssertEqual(empty.mass, 59620, accuracy: 0.5)
        XCTAssertEqual(empty.arm, 19.243, accuracy: 0.0006)
        XCTAssertEqual(takeoff.mass, 73161, accuracy: 1)
        XCTAssertEqual(takeoff.arm, 19.115, accuracy: 0.0006)
        XCTAssertEqual(r.problems, [])
    }

    func testOnlyEmptyLoadsChange() {
        var plan = FlightPlan(departureTime: Date(timeIntervalSince1970: 0))
        plan.waypoints = [Waypoint(kind: .airport, ident: "EDDK", coordinate: Coordinate(50.87, 7.14))]
        plan.blockFuel = 17500
        for loads in [nil, [], [0, 0, 0], [Double](repeating: 0, count: 7)] as [[Double]?] {
            plan.loads = loads
            var filled = StandardLoads.fill(plan, for: aircraft)
            XCTAssertEqual(filled.loads, expected)
            filled.loads = loads
            XCTAssertEqual(filled, plan) // Everything else is as before.
        }
        plan.loads = [0, 0, 0, 20]
        XCTAssertEqual(StandardLoads.fill(plan, for: aircraft), plan)
    }

    func testOtherAircraftAndOtherStations() {
        var other = aircraft
        other.identity.registration = "D-ABCD"
        XCTAssertNil(StandardLoads.loads(for: other))
        var turned = aircraft
        turned.balance?.stations.reverse()
        XCTAssertEqual(StandardLoads.loads(for: turned), expected.reversed())
        turned.balance?.stations[0].name = "Heck"
        XCTAssertNil(StandardLoads.loads(for: turned))
    }
}
