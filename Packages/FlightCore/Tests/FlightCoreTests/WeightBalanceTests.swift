import XCTest
@testable import FlightCore

final class WeightBalanceTests: XCTestCase {
    /// Round made-up numbers, so every result can be checked by hand.
    private var sample: WeightBalance {
        var b = WeightBalance()
        b.emptyMass = 700; b.emptyArm = 1.0
        b.maxTakeoffMass = 1100; b.maxLandingMass = 1050
        b.fuelArm = 1.2; b.fuelDensity = 0.72
        b.stations = [.init(name: "Vorne", arm: 1.0), .init(name: "Gepäck", arm: 2.5, maximum: 50)]
        b.envelope = [.init(arm: 0.9, mass: 600), .init(arm: 0.9, mass: 900), .init(arm: 1.0, mass: 1100), .init(arm: 1.2, mass: 1100), .init(arm: 1.2, mass: 600)]
        return b
    }

    func testHandCalculation() {
        let r = sample.compute(loads: [160, 20], takeoffFuel: 100, landingFuel: 50, fuelUnit: .liters)
        // 700 + 160 + 20 = 880 kg, moment 700 + 160 + 50 = 910
        XCTAssertEqual(r.points[.zeroFuel]!.mass, 880, accuracy: 1e-9)
        XCTAssertEqual(r.points[.zeroFuel]!.arm, 910.0 / 880, accuracy: 1e-9)
        // 100 L weigh 72 kg, moment + 86.4
        XCTAssertEqual(r.points[.takeoff]!.mass, 952, accuracy: 1e-9)
        XCTAssertEqual(r.points[.takeoff]!.arm, 996.4 / 952, accuracy: 1e-9)
        XCTAssertEqual(r.points[.landing]!.mass, 916, accuracy: 1e-9)
        XCTAssertTrue(r.isPermitted)
    }

    func testLimits() {
        let heavy = sample.compute(loads: [330, 20], takeoffFuel: 100, landingFuel: 90, fuelUnit: .liters)
        XCTAssertEqual(heavy.problems.first, .takeoffMass(over: 22))
        XCTAssertTrue(heavy.problems.contains { if case .landingMass = $0 { true } else { false } })
        let bags = sample.compute(loads: [100, 80], takeoffFuel: 10, landingFuel: 5, fuelUnit: .liters)
        XCTAssertTrue(bags.problems.contains(.stationOver(name: "Gepäck", over: 30)))
        var tail = sample
        tail.stations[1].maximum = 0
        let aft = tail.compute(loads: [0, 150], takeoffFuel: 0, landingFuel: 0, fuelUnit: .liters)
        XCTAssertEqual(aft.problems, WeightBalance.Phase.allCases.map { .balance($0) })
    }

    func testInwardCornerOnTheWay() {
        var b = sample
        // Notch between 920 and 940 kg.
        b.envelope = [.init(arm: 0.9, mass: 600), .init(arm: 0.9, mass: 1100), .init(arm: 1.2, mass: 1100), .init(arm: 1.2, mass: 940), .init(arm: 0.95, mass: 930), .init(arm: 1.2, mass: 920), .init(arm: 1.2, mass: 600)]
        XCTAssertEqual(b.compute(loads: [160, 20], takeoffFuel: 100, landingFuel: 50, fuelUnit: .liters).problems, [.balanceEnRoute])
    }

    func testEdgeIsPermitted() {
        let b = sample
        XCTAssertTrue(b.contains(arm: 0.9, mass: 700)); XCTAssertTrue(b.contains(arm: 1.2, mass: 1100)); XCTAssertTrue(b.contains(arm: 0.95, mass: 1000))
        XCTAssertFalse(b.contains(arm: 0.94, mass: 1000)); XCTAssertFalse(b.contains(arm: 1.0, mass: 1101))
    }

    func testPoundsAndGallons() {
        var b = sample
        b.massUnit = .pounds
        let r = b.compute(loads: [0, 0], takeoffFuel: 10, landingFuel: 0, fuelUnit: .usGallons)
        // 10 USG = 37.854 L = 27.255 kg = 60.09 lb
        XCTAssertEqual(r.points[.takeoff]!.mass - 700, 60.087, accuracy: 0.01)
    }

    private func file(_ block: String) -> Data {
        Data(#"{"schema_version":1,"flugzeug":{"kennung":"D-EXXX"},"leistung":{"tas_reise_kt":110,"dienstgipfelhoehe_ft":13000,"steigen":{"ias_kt":75,"rate_fpm":600,"verbrauch_h":45},"reise":{"verbrauch_h":32},"sinken":{"rate_fpm":500,"verbrauch_h":20}},"fuel":{"einheit":"L","nutzbar":150,"taxi":4,"reserve_min":45}\#(block)}"#.utf8)
    }

    func testFileRoundTrip() throws {
        XCTAssertNil(try AircraftFile.parse(file("")).balance)
        var a = try AircraftFile.parse(file(""))
        a.balance = sample
        let b = try AircraftFile.parse(try AircraftFile.export(a))
        XCTAssertEqual(b.balance, sample)
        XCTAssertEqual(try JSONDecoder().decode(Aircraft.self, from: JSONEncoder().encode(a)).balance, sample)
    }

    func testFileProblems() {
        let block = #","masse_schwerpunkt":{"einheit_masse":"T","einheit_hebel":"M","leermasse":700,"leermasse_hebel":1,"max_startmasse":1100,"fuel_hebel":1.2,"fuel_dichte_kg_l":0.72,"stationen":[{"name":"A","hebel":1},{"name":"B","hebel":"x"}],"grenzen":[{"hebel":1,"masse":600}]}"#
        XCTAssertThrowsError(try AircraftFile.parse(file(block))) { e in
            let issues = (e as? AircraftImportError)?.issues ?? []
            XCTAssertEqual(issues.map(\.path), ["masse_schwerpunkt.einheit_masse", "masse_schwerpunkt.stationen[2].hebel", "masse_schwerpunkt.grenzen"])
            XCTAssertEqual(issues.last?.kind, .tooFew(minimum: 3))
        }
    }

    func testOldPlansStillOpen() throws {
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(FlightPlan())) as! [String: Any]
        json["loads"] = nil
        XCTAssertNil(try JSONDecoder().decode(FlightPlan.self, from: JSONSerialization.data(withJSONObject: json)).loads)
    }
}
