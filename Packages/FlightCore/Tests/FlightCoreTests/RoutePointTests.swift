import XCTest
@testable import FlightCore

/// Uses the data files that ship with the app, so this shows what works without a connection.
final class RoutePointTests: XCTestCase {
    static let index = index(old: [])
    static func index(old: [Waypoint]) -> NavIndex {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../App/Resources/World").standardized
        func text(_ name: String) -> String { try! String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8) }
        return NavIndex(world: NavIndex.world(airports: text("airports.tsv"), navaids: text("navaids.tsv")), countries: [], old: old)
    }
    static let routes = [
        ("EDDK NVO MAPAD NAVAK SOGRI KENAP DIDOR LMG PPN VASUM BAN BOSIO KAMPO MOLIN HIJ SVL CLANA KORNO ABODA IBALU ERMED TOVRA VEDOD TERTO LZR BETAN CANIS LALTO GCLP", 1783.0),
        ("EDDK NVO MAPAD NAVAK KENAP SORAP BAKUP MOSEN OSLAD TERTO LZR BETAN CANIS LALTO GCLP", 1789.0),
        ("EDDK NVO MAPAD NAVAK LORTA LAGOR DESAB ATLEN BEXAL SAMAR ISORU TODKO GDV XIBUS BAFEM LALTO GCLP", 1791.0),
    ]

    func testRoutesToGranCanariaLoadCompletely() {
        for (text, expected) in Self.routes {
            let r = RouteParser.parse(text, lookup: Self.index)
            XCTAssertEqual(r.notes, [])
            XCTAssertEqual(r.waypoints.map(\.ident), text.split(separator: " ").map(String.init))
            let distance = zip(r.waypoints, r.waypoints.dropFirst()).reduce(0) { $0 + Geo.distance($1.0.coordinate, $1.1.coordinate) }
            print("ROUTE", String(format: "%.1f", distance))
            XCTAssertEqual(distance, expected, accuracy: 2)
            for w in r.waypoints { if let own = RoutePoints.all.first(where: { $0.ident == w.ident }) { XCTAssertEqual(w.coordinate, own.coordinate) } }
        }
    }

    func testOwnPointsWinNearbyButNotElsewhere() {
        XCTAssertEqual(RoutePoints.all.count, 42)
        let other = [Waypoint(kind: .fix, ident: "MAPAD", coordinate: Coordinate(50.9, 6.1)), Waypoint(kind: .fix, ident: "MAPAD", coordinate: Coordinate(10, 100))]
        let found = NavIndex(world: other, countries: [], remembered: other).waypoints(ident: "MAPAD")
        XCTAssertEqual(found.map(\.coordinate.latitude).sorted(), [10, 50.8295])
        XCTAssertEqual(Self.index.waypoints(ident: "LMG").map(\.name), ["Limoges VOR-DME"])
        XCTAssertGreaterThan(Self.index.waypoints(ident: "BAN").count, 1)
    }
}
