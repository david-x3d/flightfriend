import XCTest
@testable import FlightCore

final class RunwayTests: XCTestCase {
    func testStripsPairDirections() {
        func runway(_ d: String, _ l: Double) -> Runway { Runway(designator: d, lengthM: l, isClosed: false, isMain: false) }
        let s = RunwayStrip.strips([runway("26", 2000), runway("08", 2000), runway("08G", 350), runway("26G", 350), runway("07L", 4000), runway("25R", 3990), runway("18", 1000), runway("NE", 500)])
        XCTAssertEqual(s.map(\.name), ["07L/25R", "08/26", "18", "NE", "08G/26G"])
        XCTAssertEqual(RunwayStrip.strips([runway("9", 1), runway("27", 1)]).map(\.name), ["27/9"])
        XCTAssertEqual(RunwayStrip.strips([runway("36", 1), runway("18", 1)]).map(\.name), ["18/36"])
    }

    func testBundledLine() {
        let r = RunwayStrip.bundled("XNOR\t07\t25\t10974\t148\t1\t1\t0\t72\t252\t984\t")
        XCTAssertEqual(r.map(\.designator), ["07", "25"])
        XCTAssertEqual(r[0].lengthM, 3345); XCTAssertEqual(r[0].widthM, 45); XCTAssertEqual(r[0].surface, 1); XCTAssertEqual(r[0].isLighted, true)
        XCTAssertEqual(r[0].displacedM, 300); XCTAssertNil(r[1].displacedM); XCTAssertEqual(r[1].trueHeading, 252)
        XCTAssertEqual(RunwayStrip.bundled("XNOR\t18\t\t\t\t\t0\t1\t\t\t\t").count, 1)
    }

    /// The list that ships with the app must be readable.
    func testBundledFile() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../App/Resources/World/runways.tsv")
        let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
        XCTAssertGreaterThan(lines.count, 10_000)
        for l in lines { XCTAssertFalse(RunwayStrip.bundled(l).isEmpty, String(l)) }
    }

    func testOpenAIPDetails() throws {
        let json = #"{"items":[{"_id":"1","name":"Demo","icaoCode":"XNOR","type":0,"geometry":{"type":"Point","coordinates":[9.5,48.5]},"runways":[{"designator":"08","trueHeading":80,"operations":0,"surface":{"mainComposite":0,"pcn":"54/F/A/W/T"},"declaredDistance":{"tora":{"value":1800,"unit":0},"lda":{"value":0,"unit":0}},"pilotCtrlLighting":false,"lightingSystem":[2],"visualApproachAids":[1],"instrumentApproachAids":[{"identifier":"XYZ","type":4},{"identifier":"IXN","frequency":{"value":"110.30","unit":2},"type":0}]}]}]}"#
        let r = try XCTUnwrap(OpenAIP.airports(Data(json.utf8)).items.first?.runways.first)
        XCTAssertEqual(r.approachAid, "ILS IXN 110.30"); XCTAssertEqual(r.toraM, 1800); XCTAssertNil(r.ldaM)
        XCTAssertEqual(r.isLighted, true); XCTAssertEqual(r.hasPapi, true); XCTAssertEqual(r.pcn, "54/F/A/W/T")
    }
}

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

final class RouteTerrainTests: XCTestCase {
    func testTilesCoverTheWholeRoute() {
        let a = Coordinate(48.69, 9.22), b = Coordinate(47.26, 11.34), tiles = Set(Terrain.tiles(along: [a, b], radiusNM: 10))
        for c in Geo.path(a, b, stepNM: 1) {
            for bearing in [0.0, 90, 180, 270] { XCTAssertTrue(tiles.contains(Terrain.tile(at: Geo.destination(c, bearing: bearing, distance: 9.9)))) }
        }
        XCTAssertLessThan(tiles.count, 60)
        XCTAssertFalse(Terrain.tiles(along: [a], radiusNM: 10).isEmpty); XCTAssertTrue(Terrain.tiles(along: [], radiusNM: 10).isEmpty)
    }
}

final class AirportZoneTests: XCTestCase {
    func testLocalTimeAtDepartureAndDestination() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../App/Resources/World/zones.tsv")
        let zones = AirportZones(try String(contentsOf: file, encoding: .utf8))
        let winter = Date(timeIntervalSince1970: 1_798_000_000), summer = winter.addingTimeInterval(182 * 86400)
        func hours(_ ident: String?, _ country: String?, _ d: Date) -> Double? { zones.zone(ident: ident, country: country).map { Double($0.secondsFromGMT(for: d)) / 3600 } }
        XCTAssertEqual(hours("EDDS", nil, winter), 1); XCTAssertEqual(hours("EDDS", nil, summer), 2)
        XCTAssertEqual(hours("EGLL", nil, winter), 0); XCTAssertEqual(hours("LTAI", nil, winter), 3)
        XCTAssertEqual(hours("GCTS", nil, winter), 0); XCTAssertEqual(hours("KJFK", nil, winter), -5); XCTAssertEqual(hours("VIDP", nil, summer), 5.5)
        // Unlisted airfields: only where one time holds for the whole country.
        XCTAssertEqual(hours("XXXX", "AT", winter), 1); XCTAssertNil(hours("XXXX", "US", winter)); XCTAssertNil(hours(nil, nil, winter))
        var s = FlightSnapshot(now: winter)
        XCTAssertNil(s.value(.timeDestination))
        s.destinationZone = zones.zone(ident: "KJFK", country: nil)
        XCTAssertEqual(s.value(.timeDestination), .zoned(winter, TimeZone(identifier: "America/New_York")!))
    }
}
