import XCTest
@testable import FlightCore

final class GeoTests: XCTestCase {
    let eddl = Coordinate(51.2895, 6.7668), edds = Coordinate(48.69, 9.222)

    func testDistanceBearingAndDestinationAgree() {
        XCTAssertEqual(Geo.distance(Coordinate(0, 0), Coordinate(0, 1)), 60.04, accuracy: 0.01)
        XCTAssertEqual(Geo.bearing(Coordinate(0, 0), Coordinate(0, 1)), 90, accuracy: 1e-9)
        let d = Geo.distance(eddl, edds), b = Geo.bearing(eddl, edds)
        let p = Geo.destination(eddl, bearing: b, distance: d)
        XCTAssertEqual(p.latitude, edds.latitude, accuracy: 1e-6)
        XCTAssertEqual(p.longitude, edds.longitude, accuracy: 1e-6)
    }

    func testCrossTrackSign() {
        let o = Geo.trackOffset(Coordinate(-0.1, 0.5), from: Coordinate(0, 0), to: Coordinate(0, 1))
        XCTAssertEqual(o.cross, 6.0, accuracy: 0.02) // south of an eastbound course is right
        XCTAssertEqual(o.along, 30.02, accuracy: 0.05)
        XCTAssertLessThan(Geo.trackOffset(Coordinate(0, -0.5), from: Coordinate(0, 0), to: Coordinate(0, 1)).along, 0)
    }

    func testPathEndsMatchAndStayOnGreatCircle() {
        let p = Geo.path(eddl, Coordinate(36.8987, 30.8005))
        XCTAssertEqual(p.last, Coordinate(36.8987, 30.8005))
        for c in p { XCTAssertEqual(Geo.trackOffset(c, from: eddl, to: p.last!).cross, 0, accuracy: 0.05) }
    }

    /// Reference values from an independent WMM2025 implementation (pygeomag).
    func testMagneticDeclination() {
        for (lat, lon, km, year, expected) in [(48.69, 9.22, 0.0, 2026.97, 3.881), (51.28, 6.77, 0, 2026.97, 3.33),
                                               (40.64, -73.76, 3, 2027.5, -12.523), (-33.9, 151.2, 0, 2028, 12.863), (70, -120, 0, 2026, 17.711)] {
            XCTAssertEqual(MagneticModel.declination(at: Coordinate(lat, lon), altitudeFt: km / 0.0003048, year: year), expected, accuracy: 0.01)
        }
    }

    func testWind() throws {
        let head = try XCTUnwrap(Wind.solve(course: 90, tas: 100, windFrom: 90, windSpeed: 20))
        XCTAssertEqual(head.groundSpeed, 80, accuracy: 1e-9); XCTAssertEqual(head.correction, 0, accuracy: 1e-9)
        let cross = try XCTUnwrap(Wind.solve(course: 0, tas: 100, windFrom: 270, windSpeed: 20))
        XCTAssertEqual(cross.correction, -11.54, accuracy: 0.01); XCTAssertEqual(cross.groundSpeed, 97.98, accuracy: 0.01)
        XCTAssertNil(Wind.solve(course: 0, tas: 30, windFrom: 270, windSpeed: 40))
        XCTAssertNil(Wind.solve(course: 0, tas: 30, windFrom: 0, windSpeed: 40))
    }
}

func sampleAircraft() -> Aircraft {
    var a = Aircraft()
    a.identity.registration = "D-XMPL"
    a.performance.cruiseTas = 110; a.performance.ceilingFt = 13000
    a.performance.climb.iasKt = 75; a.performance.climb.rateFpm = 500; a.performance.climb.flow = 40
    a.performance.cruise.flow = 32
    a.performance.descent.rateFpm = 500; a.performance.descent.flow = 20
    a.fuel.usable = 200; a.fuel.taxi = 4; a.fuel.reserveMinutes = 45
    return a
}

final class PlanTests: XCTestCase {
    func plan(_ longitudes: [Double], block: Double = 80) -> FlightPlan {
        var p = FlightPlan(departureTime: Date(timeIntervalSince1970: 1_797_847_500))
        p.waypoints = longitudes.map { Waypoint(kind: .map, ident: "P\($0)", coordinate: Coordinate(0, $0), elevationFt: 0) }
        p.cruiseAltitudeFt = 5000; p.blockFuel = block
        return p
    }

    func testPhasesAndFuelAddUp() throws {
        let r = try PlanCalculator.compute(plan([0, 1, 2]), aircraft: sampleAircraft())
        XCTAssertEqual(r.distance, 120.08, accuracy: 0.01)
        XCTAssertEqual(r.phases[1].minutes, 10, accuracy: 1e-6)
        XCTAssertEqual(r.phases[3].minutes, 10, accuracy: 1e-6)
        let climbNM = 75 * 1.05 / 6, descentNM = 110.0 / 6
        XCTAssertEqual(r.phases[2].minutes, (r.distance - climbNM - descentNM) / 110 * 60, accuracy: 1e-6)
        XCTAssertEqual(r.legs.reduce(0) { $0 + $1.fuel } + 4, r.used, accuracy: 1e-9)
        XCTAssertEqual(r.legs.last!.endMinute, r.minutes, accuracy: 1e-9)
        XCTAssertEqual(r.profile.last!.fuel, r.landing, accuracy: 1e-9)
        XCTAssertEqual(r.reserve, 24, accuracy: 1e-9)
        XCTAssertTrue(r.isFuelSufficient)
    }

    func testShortFlightNeverReachesCruise() throws {
        let r = try PlanCalculator.compute(plan([0, 0.1]), aircraft: sampleAircraft())
        XCTAssertLessThan(r.topAltitudeFt, 5000)
        XCTAssertEqual(r.phases[2].minutes, 0, accuracy: 0.01)
        XCTAssertEqual(r.legs[0].distance, 6.004, accuracy: 0.001)
    }

    func testLowFuelAndProblems() throws {
        XCTAssertFalse(try PlanCalculator.compute(plan([0, 2], block: 50), aircraft: sampleAircraft()).isFuelSufficient)
        XCTAssertThrowsError(try PlanCalculator.compute(plan([0]), aircraft: sampleAircraft())) { XCTAssertEqual($0 as? PlanProblem, .tooFewWaypoints) }
        XCTAssertThrowsError(try PlanCalculator.compute(plan([0, 1]), aircraft: Aircraft())) { XCTAssertEqual($0 as? PlanProblem, .noSpeed) }
        var windy = plan([0, 1]); windy.windFrom = 0; windy.windSpeed = 150
        XCTAssertThrowsError(try PlanCalculator.compute(windy, aircraft: sampleAircraft()))
        var high = plan([0, 1]); high.cruiseAltitudeFt = 20000
        XCTAssertThrowsError(try PlanCalculator.compute(high, aircraft: sampleAircraft())) { XCTAssertEqual($0 as? PlanProblem, .aboveCeiling) }
    }

    func testProgressSequencingAndDirect() throws {
        let p = plan([0, 1, 2])
        var n = Navigator()
        func fix(_ lat: Double, _ lon: Double) -> Fix {
            Fix(time: p.departureTime, coordinate: Coordinate(lat, lon), altitudeFt: 5000, groundSpeed: 120, track: 90, horizontalAccuracyM: 5, verticalAccuracyM: 8)
        }
        n.update(position: Coordinate(0.05, 0.5), waypoints: p.waypoints)
        let a = try XCTUnwrap(RouteProgress(fix: fix(0.05, 0.5), plan: p, navigator: n))
        XCTAssertEqual(a.next.ident, "P1.0"); XCTAssertEqual(a.crossTrack, -3.0, accuracy: 0.01)
        XCTAssertEqual(a.next.minutes!, 15.08, accuracy: 0.05)
        XCTAssertEqual(a.destination.distance, a.next.distance + 60.04, accuracy: 0.01)
        n.update(position: Coordinate(0.05, 1.01), waypoints: p.waypoints)
        XCTAssertEqual(n.target, 2)
        n.direct(to: 1, from: Coordinate(1, 1))
        XCTAssertEqual(RouteProgress(fix: fix(1, 1), plan: p, navigator: n)!.desiredTrack, 180, accuracy: 0.01)
        var slow = fix(0, 0.5); slow.groundSpeed = 3
        XCTAssertNil(RouteProgress(fix: slow, plan: p, navigator: n)!.next.eta)
    }

    func testDataFieldsShowNothingWithoutData() {
        let empty = FlightSnapshot(now: Date())
        for kind in DataFieldKind.allCases where kind != .timeUtc && kind != .timeLocal { XCTAssertNil(empty.value(kind), kind.rawValue) }
        XCTAssertEqual(Set(DataFieldKind.Group.allCases.flatMap(\.fields)), Set(DataFieldKind.allCases))
    }

    func testFuelEstimate() {
        var e = FuelEstimator(block: 80, taxi: 4)
        let t = Date(timeIntervalSince1970: 0)
        for i in 0...60 {
            e.update(Fix(time: t.addingTimeInterval(Double(i) * 60), coordinate: Coordinate(0, 0), altitudeFt: 3000, groundSpeed: 110, track: 0,
                         horizontalAccuracyM: 5, verticalAccuracyM: 5), performance: sampleAircraft().performance)
        }
        XCTAssertEqual(e.remaining, 44, accuracy: 1e-6)
    }
}

final class AircraftFileTests: XCTestCase {
    func testRoundTrip() throws {
        var a = sampleAircraft()
        a.safety.dinghies.count = 1; a.safety.radio.elt = true; a.fuel.unit = .usGallons; a.identity.modeS = "3C0000"
        let data = try AircraftFile.export(a)
        var b = try AircraftFile.parse(data)
        b.id = a.id
        XCTAssertEqual(a, b)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("\"schema_version\" : 1"))
    }

    func testReportsEveryProblemWithPath() throws {
        var json = try JSONSerialization.jsonObject(with: AircraftFile.export(sampleAircraft())) as! [String: Any]
        var l = json["leistung"] as! [String: Any], s = l["steigen"] as! [String: Any]
        s["rate_fpm"] = "schnell"; l["steigen"] = s; l["tas_reise_kt"] = true; json["leistung"] = l
        var f = json["fuel"] as! [String: Any]
        f["einheit"] = "KG"; f.removeValue(forKey: "nutzbar"); json["fuel"] = f
        let data = try JSONSerialization.data(withJSONObject: json)
        XCTAssertThrowsError(try AircraftFile.parse(data)) { error in
            let issues = (error as! AircraftImportError).issues
            XCTAssertEqual(Set(issues), [
                ImportIssue(path: "leistung.steigen.rate_fpm", kind: .wrongType(expected: .number, found: "schnell")),
                ImportIssue(path: "leistung.tas_reise_kt", kind: .wrongType(expected: .number, found: "true")),
                ImportIssue(path: "fuel.einheit", kind: .notAllowed(options: ["L", "USG"])),
                ImportIssue(path: "fuel.nutzbar", kind: .missing),
            ])
        }
    }

    func testUnreadableAndVersion() {
        XCTAssertThrowsError(try AircraftFile.parse(Data("nope".utf8))) { XCTAssertEqual(($0 as! AircraftImportError).issues[0].kind, .unreadable) }
        XCTAssertThrowsError(try AircraftFile.parse(Data("{\"schema_version\":2}".utf8))) { XCTAssertEqual(($0 as! AircraftImportError).issues[0].kind, .unsupportedVersion("2")) }
    }

    func testOptionalGroupsMayBeAbsent() throws {
        let json = #"{"schema_version":1,"flugzeug":{"kennung":"D-XMPL"},"leistung":{"tas_reise_kt":100,"dienstgipfelhoehe_ft":12000,"steigen":{"ias_kt":70,"rate_fpm":500,"verbrauch_h":30},"reise":{"verbrauch_h":25},"sinken":{"rate_fpm":500,"verbrauch_h":15}},"fuel":{"sorte":"AVGAS","einheit":"l","nutzbar":100,"taxi":0,"reserve_min":30}}"#
        XCTAssertEqual(try AircraftFile.parse(Data(json.utf8)).fuel.unit, .liters)
    }
}

final class RouteTests: XCTestCase {
    static let index: NavIndex = {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../App/Resources/World")
        let world = NavIndex.world(airports: try! String(contentsOf: dir.appendingPathComponent("airports.tsv"), encoding: .utf8),
                                   navaids: try! String(contentsOf: dir.appendingPathComponent("navaids.tsv"), encoding: .utf8))
        // Placeholder fixes from the example routes, which exist in no public data set.
        let fixes = [("PNIS", 51.0, 7.5), ("TITS", 50.8, 8.0), ("MANDY", 51.1, 8.2), ("WPT1", 51.0, 7.0), ("WPT2", 50.5, 7.5)]
        return NavIndex(world: world + fixes.map { Waypoint(kind: .reportingPoint, ident: $0.0, coordinate: Coordinate($0.1, $0.2)) }, countries: [])
    }()
    func parse(_ s: String) -> ParsedRoute { RouteParser.parse(s, lookup: Self.index) }
    func idents(_ s: String) -> [String] { parse(s).waypoints.map(\.ident) }

    func test01WaypointsPickTheEuropeanOnes() {
        let r = parse("EDDL DKB MUN KFT LTAI")
        XCTAssertEqual(r.waypoints.map(\.ident), ["EDDL", "DKB", "MUN", "KFT", "LTAI"])
        XCTAssertEqual(r.waypoints[1].coordinate.longitude, 10.24, accuracy: 0.01)
        XCTAssertEqual(r.waypoints[2].coordinate.latitude, 48.18, accuracy: 0.01)
        XCTAssertTrue(r.waypoints[3].name.hasSuffix("VOR-DME")); XCTAssertTrue(r.notes.isEmpty)
    }
    func test02RoundTrip() { XCTAssertEqual(idents("EDDL PNIS TITS MANDY EDDL"), ["EDDL", "PNIS", "TITS", "MANDY", "EDDL"]) }
    func test03Direct() { XCTAssertEqual(idents("EDDL DCT DKB DCT MUN DCT EDDL"), ["EDDL", "DKB", "MUN", "EDDL"]) }
    func test04AirwayBecomesDirectAndIsReported() {
        let r = parse("EDDL WPT1 UL000 WPT2 EDDL")
        XCTAssertEqual(r.waypoints.map(\.ident), ["EDDL", "WPT1", "WPT2", "EDDL"])
        XCTAssertEqual(r.notes, [RouteNote(token: "UL000", kind: .airwayAsDirect)])
    }
    func test05DecimalCoordinates() {
        let r = parse("EDDL N51.35/E8.65 N50.25/E11.0 EDDL")
        XCTAssertEqual(r.waypoints[1].coordinate, Coordinate(51.35, 8.65)); XCTAssertEqual(r.waypoints[2].coordinate, Coordinate(50.25, 11))
    }
    func test06IcaoCoordinates() {
        let r = parse("EDDL 5121N00839E 50N011E EDDL")
        XCTAssertEqual(r.waypoints[1].coordinate.latitude, 51.35, accuracy: 1e-9); XCTAssertEqual(r.waypoints[1].coordinate.longitude, 8.65, accuracy: 1e-9)
        XCTAssertEqual(r.waypoints[2].coordinate, Coordinate(50, 11))
        XCTAssertEqual(RouteParser.coordinate("3354S07040W")!.longitude, -70.6667, accuracy: 0.001)
        XCTAssertNil(RouteParser.coordinate("5199N00839E"))
    }
    func test07RadialIsMagnetic() {
        let r = parse("EDDL DKB090025 EDDL"), dkb = Self.index.waypoints(ident: "DKB").first { $0.coordinate.longitude > 0 }!
        let c = r.waypoints[1].coordinate
        XCTAssertEqual(Geo.distance(dkb.coordinate, c), 25, accuracy: 0.01)
        XCTAssertEqual(Geo.bearing(dkb.coordinate, c), 90 + MagneticModel.declination(at: dkb.coordinate), accuracy: 0.05)
    }
    func test08SpeedAndLevel() {
        let r = parse("N0450F360 DKB MUN")
        XCTAssertEqual(r.cruiseTas, 450); XCTAssertEqual(r.altitudeFt, 36000); XCTAssertEqual(r.waypoints.count, 2)
        XCTAssertEqual(parse("N0110A045 EDDL MUN").altitudeFt, 4500)
        XCTAssertEqual(parse("M082F350 EDDL MUN").cruiseTas!, 473, accuracy: 2)
    }
    func test09Runways() {
        let r = parse("EDDL/23L DKB LTAI/36C")
        XCTAssertEqual(r.waypoints.map(\.runway), ["23L", nil, "36C"]); XCTAssertEqual(r.waypoints.map(\.ident), ["EDDL", "DKB", "LTAI"])
    }
    func test10SeparatorsAndCase() {
        XCTAssertEqual(idents("eddl, dkb, mun, ltai"), ["EDDL", "DKB", "MUN", "LTAI"])
        XCTAssertEqual(idents("eddl\ndkb\n\nmun\n"), ["EDDL", "DKB", "MUN"])
    }
    func testUnknownIsReportedNotInvented() {
        let r = parse("EDDL QQQQQ MUN")
        XCTAssertEqual(r.waypoints.map(\.ident), ["EDDL", "MUN"]); XCTAssertEqual(r.notes, [RouteNote(token: "QQQQQ", kind: .unknown)])
    }
    func testTextReadsBack() {
        var p = FlightPlan(); p.waypoints = parse("EDDL/23L N51.35/E8.65 LTAI").waypoints
        XCTAssertEqual(parse(RouteParser.text(for: p)).waypoints.map(\.coordinate), p.waypoints.map(\.coordinate))
    }
    func testSearch() {
        XCTAssertEqual(Self.index.search("eddl", near: nil).first?.ident, "EDDL")
        XCTAssertEqual(Self.index.search("dusseldorf", near: nil).first?.ident, "EDDL")
    }
}

final class DataTests: XCTestCase {
    func testMetar() {
        let m = Metar("METAR XSEE 210820Z 24012G25KT 6000 -RA BKN024 04/M02 Q1018 TEMPO 3000 BKN008")
        XCTAssertEqual(m.windDirection, 240); XCTAssertEqual(m.gust, 25); XCTAssertEqual(m.visibilityM, 6000); XCTAssertEqual(m.weather, ["-RA"])
        XCTAssertEqual(m.ceilingFt, 2400); XCTAssertEqual(m.dewPoint, -2); XCTAssertEqual(m.qnhHpa, 1018); XCTAssertEqual(m.category, .mvfr)
        let us = Metar("METAR KJFK 212251Z 27012KT 1 1/2SM OVC004 09/M10 A2991 RMK AO2 SLP128")
        XCTAssertEqual(us.visibilityM!, 2414, accuracy: 1); XCTAssertEqual(us.qnhHpa!, 1012.9, accuracy: 0.1); XCTAssertEqual(us.category, .lifr)
        XCTAssertTrue(Metar("EDDS 212320Z VRB02KT CAVOK 03/02 Q1005").windVariable)
        XCTAssertNil(Metar("EDDS 212320Z NIL").category)
    }

    /// Unmodified responses captured from aviationweather.gov.
    func testLiveWeatherResponses() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures")
        let r = try AviationWeather.merge(metars: Data(contentsOf: dir.appendingPathComponent("metar.json")), tafs: Data(contentsOf: dir.appendingPathComponent("taf.json")))
        let s = try XCTUnwrap(r.first { $0.station == "EDDS" })
        XCTAssertNotNil(s.metarTime); XCTAssertNotNil(s.tafTime); XCTAssertNotNil(s.tafEnd)
        XCTAssertEqual(s.decoded?.category, .mvfr); XCTAssertEqual(r.first { $0.station == "KJFK" }?.decoded?.category, .vfr)
        XCTAssertEqual(try AviationWeather.merge(metars: Data(), tafs: Data()), [])
    }

    func testNotamDecodingAndCategories() throws {
        let json = #"{"total":1,"rows":[{"code23":"FA","code45":"LT","endvalidity":1493596740,"estimation":null,"fir":"EDGG","id":1499589,"itema":["EDDS"],"itemd":null,"iteme":"MIL SIDE NO TRANSIENT ALERT AVBL","number":825,"series":"P","startvalidity":1485763560,"year":17}]}"#
        let n = try Autorouter.decode(Data(json.utf8)).notams[0]
        XCTAssertEqual(n.id, "P0825/17"); XCTAssertEqual(n.category, .services)
        func category(_ s: String, _ c: String, _ t: String) -> Notam.Category {
            Notam(id: "", locations: [], text: t, start: Date(), end: nil, subject: s, condition: c).category
        }
        XCTAssertEqual(category("FU", "AU", ""), .fuel)
        XCTAssertEqual(category("XX", "XX", "AVGAS 100LL NOT AVBL DUE TO MAINT"), .fuel)
        XCTAssertEqual(category("XX", "XX", "NO FUEL AVBL"), .fuel)
        XCTAssertEqual(category("MR", "LC", "RWY 07/25 CLSD"), .runwayClosed)
        XCTAssertEqual(category("FA", "LC", "AD CLSD"), .aerodromeClosed)
        XCTAssertEqual(category("MX", "LC", "TWY A CLSD"), .taxiway)
        XCTAssertEqual(category("OB", "CE", "CRANE ERECTED"), .obstacle)
        XCTAssertEqual(String(decoding: Autorouter.tokenBody(user: "a+b@c.de", password: "x&y"), as: UTF8.self), "grant_type=client_credentials&client_id=a%2Bb%40c.de&client_secret=x%26y")
    }

    func testOpenAipAirport() throws {
        let json = #"{"page":1,"nextPage":2,"items":[{"_id":"1","name":"Demo","icaoCode":"XNOR","type":2,"geometry":{"type":"Point","coordinates":[9.5,48.5]},"elevation":{"value":300,"unit":0,"referenceDatum":1},"ppr":true,"services":{"fuelTypes":[6]},"frequencies":[{"value":"119.005","unit":2,"type":16,"name":"Demo Radio","primary":true}],"runways":[{"designator":"08","trueHeading":80,"operations":1,"mainRunway":true,"surface":{"mainComposite":2},"dimension":{"length":{"value":800,"unit":0},"width":{"value":30,"unit":0}}}]},{"broken":true}]}"#
        let r = try OpenAIP.airports(Data(json.utf8)), a = r.items[0]
        XCTAssertEqual(r.items.count, 1); XCTAssertEqual(r.next, 2); XCTAssertEqual(a.elevationFt!, 984.25, accuracy: 0.01)
        XCTAssertEqual(AirportNotice.notices(for: a, fuelGrade: "AVGAS 100LL"), [.runwayClosed("08"), .gradeNotListed(available: [.ul91]), .priorPermission])
        XCTAssertFalse(AirportNotice.notices(for: a, fuelGrade: "UL91").contains { if case .gradeNotListed = $0 { true } else { false } })
        var b = a; b.fuels = []
        XCTAssertTrue(AirportNotice.notices(for: b, fuelGrade: nil).contains(.noFuelListed))
    }

    func testAirspaceAndLimits() throws {
        let json = #"{"items":[{"_id":"1","name":"CTR","type":4,"icaoClass":3,"geometry":{"type":"Polygon","coordinates":[[[9,48],[10,48],[10,49],[9,49],[9,48]]]},"lowerLimit":{"value":0,"unit":1,"referenceDatum":0},"upperLimit":{"value":65,"unit":6,"referenceDatum":2}}]}"#
        let a = try OpenAIP.airspaces(Data(json.utf8)).items[0]
        XCTAssertEqual(a.lower.label, "GND"); XCTAssertEqual(a.upper.label, "FL 65"); XCTAssertEqual(a.typeLabel, "CTR D")
        XCTAssertTrue(a.contains(Coordinate(48.5, 9.5))); XCTAssertFalse(a.contains(Coordinate(47.5, 9.5)))
        XCTAssertEqual(AltitudeLimit(value: 1000, unit: .feet, datum: .ground).label, "1000 AGL")
    }

    func testTerrainTiles() {
        XCTAssertEqual(Terrain.tile(at: Coordinate(48.69, 9.222)), TileID(z: 10, x: 538, y: 353))
        let t = TileID(z: 10, x: 538, y: 353)
        XCTAssertTrue(t.bounds.contains(Coordinate(48.69, 9.222)))
        let square = [Coordinate(48, 9), Coordinate(48, 11), Coordinate(50, 11), Coordinate(50, 9), Coordinate(48, 9)]
        let covering = Set(Terrain.tiles(covering: [square])), box = Set(Terrain.tiles(in: BoundingBox(square)!))
        XCTAssertEqual(covering, box)
        XCTAssertEqual(Terrain.decode(rgba: [UInt8](repeating: 128, count: 262144))![0], 128.5, accuracy: 0.001)
    }

    func testTerrainAlert() {
        let fix = Fix(time: Date(), coordinate: Coordinate(48, 9), altitudeFt: 3000, groundSpeed: 120, track: 90, horizontalAccuracyM: 5, verticalAccuracyM: 5)
        let wall = { (c: Coordinate) -> Double? in c.longitude > 9.03 ? 2900 : 1000 }
        XCTAssertEqual(TerrainAlert.evaluate(fix: fix, verticalSpeed: 0, airports: [], ground: wall), .warning)
        XCTAssertEqual(TerrainAlert.evaluate(fix: fix, verticalSpeed: 0, airports: [], ground: { $0.longitude > 9.075 ? 2900 : 1000 }), .caution)
        XCTAssertEqual(TerrainAlert.evaluate(fix: fix, verticalSpeed: 0, airports: [Coordinate(48, 9.01)], ground: wall), .none)
        XCTAssertEqual(TerrainAlert.evaluate(fix: fix, verticalSpeed: 0, airports: [], ground: { _ in nil }), .none)
    }

    func testTrackLogAndDetection() {
        var d = FlightDetector(), events: [FlightDetector.Event] = [], log = TrackLog(title: "A & B", aircraft: "D-XMPL")
        let t = Date(timeIntervalSince1970: 1_797_847_500)
        for i in 0..<200 {
            let gs = i < 20 ? 5.0 : i < 100 ? 90 : 4
            let f = Fix(time: t.addingTimeInterval(Double(i)), coordinate: Coordinate(48, 9 + Double(i) / 1000), altitudeFt: Double(i) * 10, groundSpeed: gs,
                        track: 350 + Double(i % 2) * 20 - (i % 2 == 1 ? 360 : 0), horizontalAccuracyM: 5, verticalAccuracyM: 5)
            if let e = d.update(f) { events.append(e) }
            log.points.append(f)
        }
        XCTAssertEqual(events, [.takeoff, .landing])
        XCTAssertEqual(log.fix(at: t.addingTimeInterval(10.5))!.altitudeFt, 105, accuracy: 1e-6)
        XCTAssertEqual(log.fix(at: t.addingTimeInterval(10.5))!.track!, 0, accuracy: 1e-6)
        XCTAssertTrue(log.gpx.contains("A &amp; B"))
    }
}

final class ReadmeTests: XCTestCase {
    /// The documented example must stay importable.
    func testReadmeExampleImports() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../README.md")
        let text = try String(contentsOf: file, encoding: .utf8)
        let examples = text.components(separatedBy: "```json\n").dropFirst().map { $0.components(separatedBy: "```")[0].trimmingCharacters(in: .newlines) }
        XCTAssertEqual(examples, [AircraftFormat.example(.english), AircraftFormat.example(.german)])
        for example in examples { XCTAssertEqual(try AircraftFile.parse(Data(example.utf8)).identity.registration, "D-XMPL") }
    }
}

final class AircraftFormatTests: XCTestCase {
    private typealias Object = [String: Any]

    func testBothLanguagesHoldTheSameAircraft() throws {
        var german = try AircraftFile.parse(Data(AircraftFormat.example(.german).utf8)), english = try AircraftFile.parse(Data(AircraftFormat.example(.english).utf8))
        german.id = english.id
        XCTAssertEqual(german, english)
        // Values stay as they are, even when they look like a field name.
        english.identity.owner = "kennung"; english.identity.model = "say \"kennung\" : x"; german = english
        for language in AircraftLanguage.allCases {
            let data = try AircraftFile.export(english, language: language), text = String(decoding: data, as: UTF8.self)
            XCTAssertTrue(text.contains(language == .english ? "\"registration\"" : "\"kennung\""))
            var back = try AircraftFile.parse(data)
            back.id = german.id
            XCTAssertEqual(back, german)
        }
        let words = AircraftLanguage.names.flatMap { [$0.key, $0.value] }
        XCTAssertEqual(Set(words).count, words.count)
    }

    func testProblemsUseTheLanguageOfTheFile() throws {
        func paths(_ s: String) -> [String] { do { _ = try AircraftFile.parse(Data(s.utf8)); return [] } catch { return (error as! AircraftImportError).issues.map(\.path) } }
        let english = AircraftFormat.example(.english).replacingOccurrences(of: "\"usable\": 201", with: "\"usable\": \"x\"").replacingOccurrences(of: "\"arm\": 2.4", with: "\"arm\": \"x\"")
        XCTAssertEqual(paths(english), ["fuel.usable", "weight_balance.stations[2].arm"])
        XCTAssertEqual(paths(AircraftFormat.example(.german).replacingOccurrences(of: "\"nutzbar\": 201", with: "\"nutzbar\": 0")), ["fuel.nutzbar"])
        // Mixed files are read as well.
        XCTAssertEqual(paths(AircraftFormat.example(.german).replacingOccurrences(of: "\"kennung\"", with: "\"registration\"")), [])
    }

    /// Returns the object with the value at the path replaced, or removed for nil. "[]" means the first entry.
    private func changed(_ o: Object, _ path: [String], to value: Any?) -> Object {
        var o = o
        if path.count == 1 { o[path[0]] = value; return o }
        let rest = Array(path.dropFirst())
        if path[0].hasSuffix("[]") {
            let key = String(path[0].dropLast(2))
            var list = o[key] as! [Object]
            list[0] = changed(list[0], rest, to: value)
            o[key] = list
        } else { o[path[0]] = changed(o[path[0]] as! Object, rest, to: value) }
        return o
    }

    private func issues(_ o: Object) throws -> [ImportIssue] {
        do { _ = try AircraftFile.parse(JSONSerialization.data(withJSONObject: o)); return [] } catch let e as AircraftImportError { return e.issues }
    }

    private func keys(_ value: Any, _ path: String = "") -> Set<String> {
        if let o = value as? Object { return Set(o.flatMap { keys($1, path.isEmpty ? $0 : path + "." + $0) }) }
        if let list = value as? [Object] { return Set(list.flatMap { keys($0, path + "[]") }) }
        return [path]
    }

    /// Every rule in the help must be the rule of the importer.
    func testHelpMatchesImporter() throws {
        try AircraftLanguage.allCases.forEach(checkHelp)
    }

    private func checkHelp(_ language: AircraftLanguage) throws {
        let example = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(AircraftFormat.example(language).utf8)) as? Object)
        XCTAssertEqual(try issues(example), [])
        let all = AircraftFormat.blocks.flatMap { b in b.fields.map { (language.path(b.path + "." + $0.key), $0) } }
        XCTAssertEqual(Set(all.map(\.0)).union(["schema_version"]), keys(example))
        for (path, f) in all {
            let parts = path.split(separator: ".").map(String.init)
            func kinds(_ v: Any?) throws -> [ImportIssue.Kind] { try issues(changed(example, parts, to: v)).map(\.kind) }
            XCTAssertEqual(try kinds(nil), f.need == .optional ? [] : [.missing], path)
            let wrong: Any = f.type == .text ? 5 : "x"
            XCTAssertEqual(try kinds(wrong), [.wrongType(expected: f.type, found: "\(wrong)")], path)
            if let r = f.range {
                let tooHigh: [ImportIssue.Kind] = [.outOfRange(min: r.lowerBound, max: r.upperBound)]
                XCTAssertEqual(try kinds(r.upperBound + 1), tooHigh, path)
                XCTAssertEqual(try kinds(r.lowerBound - 1), tooHigh, path)
            } else { XCTAssertTrue(f.type == .text || f.type == .yesNo, path) }
            if !f.options.isEmpty { XCTAssertEqual(try kinds("?"), [.notAllowed(options: f.options)], path) }
        }
    }
}
