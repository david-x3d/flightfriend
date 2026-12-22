import XCTest
@testable import FlightCore

final class ImportTests: XCTestCase {
    private let index = NavIndex(world: [
        Waypoint(kind: .airport, ident: "EDDK", name: "Köln Bonn", coordinate: Coordinate(50.8659, 7.1427), elevationFt: 302),
        Waypoint(kind: .airport, ident: "EDDL", name: "Düsseldorf", coordinate: Coordinate(51.2895, 6.7668), elevationFt: 147),
    ], countries: [])

    private let file = """
    <?xml version="1.0" encoding="utf-8"?>
    <flight-plan xmlns="http://www8.garmin.com/xmlschemas/FlightPlan/v1">
      <created>2026-12-22T10:00:00Z</created>
      <waypoint-table>
        <waypoint><identifier>EDDL</identifier><type>AIRPORT</type><country-code>ED</country-code><lat>51.2809</lat><lon>6.7573</lon><comment/></waypoint>
        <waypoint><identifier>TESTA</identifier><type>INT</type><country-code>ED</country-code><lat>51.0</lat><lon>6.9</lon><comment/></waypoint>
        <waypoint><identifier>EDDK</identifier><type>AIRPORT</type><country-code>ED</country-code><lat>50.8659</lat><lon>7.1427</lon><comment/></waypoint>
      </waypoint-table>
      <route>
        <route-name>EDDK/EDDL</route-name><flight-plan-index>1</flight-plan-index>
        <route-point><waypoint-identifier>EDDK</waypoint-identifier><waypoint-type>AIRPORT</waypoint-type><waypoint-country-code>ED</waypoint-country-code></route-point>
        <route-point><waypoint-identifier>TESTA</waypoint-identifier><waypoint-type>INT</waypoint-type><waypoint-country-code>ED</waypoint-country-code></route-point>
        <route-point><waypoint-identifier>NOPOS</waypoint-identifier><waypoint-type>INT</waypoint-type><waypoint-country-code>ED</waypoint-country-code></route-point>
        <route-point><waypoint-identifier>EDDL</waypoint-identifier><waypoint-type>AIRPORT</waypoint-type><waypoint-country-code>ED</waypoint-country-code></route-point>
      </route>
    </flight-plan>
    """

    private func route(_ data: Data) throws -> ParsedRoute {
        guard case .route(let r) = try ImportReader.read(data, lookup: index) else { throw ImportFailure.unreadable }
        return r
    }

    func testGarminFileFollowsTheRouteOrder() throws {
        let r = try route(Data(file.utf8))
        XCTAssertEqual(r.waypoints.map(\.ident), ["EDDK", "TESTA", "EDDL"])
        XCTAssertEqual(r.waypoints[2].name, "Düsseldorf")
        XCTAssertEqual(r.waypoints[1].kind, .fix)
        XCTAssertEqual(r.waypoints[1].coordinate.latitude, 51, accuracy: 1e-6)
        XCTAssertEqual(r.notes, [RouteNote(token: "NOPOS", kind: .unknown)])
    }

    func testPrefixesByteOrderMarkAndOtherEncodings() throws {
        let prefixed = file.replacingOccurrences(of: "<flight-plan xmlns=", with: "<g:flight-plan xmlns:g=").replacingOccurrences(of: "</flight-plan>", with: "</g:flight-plan>")
        XCTAssertEqual(try route(Data([0xEF, 0xBB, 0xBF]) + Data(prefixed.utf8)).waypoints.count, 3)
        XCTAssertEqual(try route(file.data(using: .utf16)!).waypoints.count, 3)
        XCTAssertEqual(try route(Data(file.replacingOccurrences(of: "\n", with: "\r\n").utf8)).waypoints.count, 3)
    }

    func testPointsFromAFileWorkAsText() throws {
        let points = try route(Data(file.utf8)).waypoints
        let next = NavIndex(world: [], countries: [], remembered: points)
        let r = RouteParser.parse("EDDK TESTA EDDL", lookup: next)
        XCTAssertEqual(r.waypoints.count, 3)
        XCTAssertTrue(r.notes.isEmpty)
        // The text shown after an import has to be accepted again.
        var plan = FlightPlan(); plan.waypoints = points
        XCTAssertEqual(RouteParser.text(for: plan), "EDDK TESTA EDDL")
    }

    func testTextAndAircraft() throws {
        XCTAssertEqual(try route(Data(" eddk\neddl ".utf8)).waypoints.map(\.ident), ["EDDK", "EDDL"])
        let a = sampleAircraft()
        guard case .aircraft(let b) = try ImportReader.read(try AircraftFile.export(a), lookup: index) else { return XCTFail() }
        XCTAssertEqual(b.identity.registration, "D-XMPL")
    }

    func testEveryProblemIsReported() {
        func failure(_ data: Data) -> ImportFailure? {
            do { _ = try ImportReader.read(data, lookup: index); return nil } catch { return error as? ImportFailure }
        }
        XCTAssertEqual(failure(Data()), .empty)
        XCTAssertEqual(failure(Data("  \n".utf8)), .empty)
        XCTAssertEqual(failure(Data([0x50, 0x4B, 0, 0, 1])), .unreadable)
        XCTAssertEqual(failure(Data("<html><body>x</body></html>".utf8)), .notAFlightPlan)
        XCTAssertEqual(failure(Data(file.prefix(600).utf8)), .notAFlightPlan)
        XCTAssertEqual(failure(Data("QQQQQ".utf8)), .noWaypoints(["QQQQQ"]))
        guard case .aircraft(let issues)? = failure(Data("{\"schema_version\": 1}".utf8)) else { return XCTFail() }
        XCTAssertFalse(issues.isEmpty)
    }
}
