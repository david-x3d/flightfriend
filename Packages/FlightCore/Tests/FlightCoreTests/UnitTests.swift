import XCTest
@testable import FlightCore

final class UnitTests: XCTestCase {
    func testScales() {
        XCTAssertEqual(UnitSettings.Speed.kilometers.scale.show(100), 185.2, accuracy: 1e-9)
        XCTAssertEqual(UnitSettings.Speed.miles.scale.show(100), 115.078, accuracy: 0.001)
        XCTAssertEqual(UnitSettings.Speed.meters.scale.show(100), 51.444, accuracy: 0.001)
        XCTAssertEqual(UnitSettings.Distance.miles.scale.show(10), 11.5078, accuracy: 0.0001)
        XCTAssertEqual(UnitSettings.Altitude.meters.scale.show(1000), 304.8, accuracy: 1e-9)
        XCTAssertEqual(UnitSettings.VerticalSpeed.meters.scale.show(500), 2.54, accuracy: 1e-9)
        XCTAssertEqual(UnitSettings.Length.feet.scale.show(3048), 10000, accuracy: 1e-6)
        XCTAssertEqual(UnitSettings.Pressure.inches.scale.show(1013.25), 29.92, accuracy: 0.005)
        XCTAssertEqual(UnitSettings.Temperature.fahrenheit.show(-40), -40, accuracy: 1e-9)
        XCTAssertEqual(UnitSettings.Altitude.meters.scale.base(UnitSettings.Altitude.meters.scale.show(9500)), 9500, accuracy: 1e-9)
    }

    func testFuelAndMassFollowProfileUntilChosen() {
        var u = UnitSettings()
        XCTAssertEqual(u.fuelScale(.usGallons), UnitScale("USG", 1, 1)); XCTAssertEqual(u.massScale(.pounds).symbol, "lb")
        u.fuel = .liters; u.mass = .kilograms
        XCTAssertEqual(u.fuelScale(.usGallons).show(10), 37.854, accuracy: 0.001)
        XCTAssertEqual(u.massScale(.pounds).show(1000), 453.592, accuracy: 0.001)
        XCTAssertEqual(u.massScale(.kilograms).factor, 1)
    }

    func testAirspaceLimits() {
        XCTAssertEqual(AltitudeLimit(value: 4500, unit: .feet, datum: .seaLevel).label, "4500")
        XCTAssertEqual(AltitudeLimit(value: 1000, unit: .feet, datum: .ground).label(in: .meters), "305 m AGL")
        XCTAssertEqual(AltitudeLimit(value: 100, unit: .flightLevel, datum: .standard).label(in: .meters), "FL 100")
    }
}
