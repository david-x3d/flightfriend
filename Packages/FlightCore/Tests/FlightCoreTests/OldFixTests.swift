import XCTest
@testable import FlightCore

final class OldFixTests: XCTestCase {
    func testWindowsLineEndsAndOtherNames() {
        let file = "I\r\n600 Version - data cycle 2013.10\r\n\r\n 50.829500  006.019070 MAPAD\r\n-10.500000 -010.000000 gagmo\r\n 50.0 006.0 UL607\r\n 50.0 006.0 N\r\n 50.0 006.0 X-RAY\r\n 95.0 006.0 WRONG\r\n99\r\n"
        let found = OldFixes.parse(Data(file.utf8))
        XCTAssertEqual(found.map(\.ident), ["MAPAD", "GAGMO"])
        XCTAssertEqual(found.map(\.coordinate), [Coordinate(50.8295, 6.01907), Coordinate(-10.5, -10)])
        XCTAssertEqual(Set(found.map(\.name)), [OldFixes.label])
    }

    func testGzipHeader() {
        let body: [UInt8] = [1, 2, 3], end = [UInt8](repeating: 9, count: 8)
        let start: [UInt8] = [0x1F, 0x8B, 8], rest: [UInt8] = [0, 0, 0, 0, 0, 3], name = Array("fix.dat".utf8)
        let plain: [UInt8] = start + [0] + rest + body
        let named: [UInt8] = start + [8] + rest + name
        XCTAssertEqual(OldFixes.deflated(Data(plain + end)), Data(body))
        XCTAssertEqual(OldFixes.deflated(Data(named + [0] + body + end)), Data(body))
        XCTAssertNil(OldFixes.deflated(Data("<html>not a gzip file</html>".utf8)))
    }

    func testNewerPointsWin() {
        func fix(_ ident: String, _ lat: Double, _ lon: Double, _ name: String = "") -> Waypoint { Waypoint(kind: .fix, ident: ident, name: name, coordinate: Coordinate(lat, lon)) }
        let old = [fix("MAPAD", 50.9, 6.1, OldFixes.label), fix("ABCDE", 48, 10, OldFixes.label), fix("ABCDE", 10, 100, OldFixes.label), fix("ABCDF", 48, 11, OldFixes.label)]
        let index = NavIndex(world: [], countries: [], remembered: [fix("ABCDE", 48.2, 10)], old: old)
        XCTAssertEqual(index.waypoints(ident: "MAPAD").map(\.coordinate), [Coordinate(50.8295, 6.01907)])
        XCTAssertEqual(index.waypoints(ident: "ABCDE").map(\.coordinate.latitude), [48.2, 10])
        XCTAssertEqual(index.search("abcd", near: Coordinate(48, 11)).map(\.ident), ["ABCDF", "ABCDE", "ABCDE"])
        XCTAssertEqual(index.search("ABCDF", near: nil).first?.name, OldFixes.label)
    }

    /// Needs the real file, which is not part of this repository: FIXES_2013=/path/to/fix.dat swift test
    func testRealFile() throws {
        guard let path = ProcessInfo.processInfo.environment["FIXES_2013"] else { throw XCTSkip("no file") }
        let start = Date(), old = OldFixes.parse(try Data(contentsOf: URL(fileURLWithPath: path)))
        print("POINTS", old.count, "parsed in", Date().timeIntervalSince(start))
        XCTAssertGreaterThan(old.count, 80_000)
        let index = RoutePointTests.index(old: old)
        print("INDEX", Date().timeIntervalSince(start))
        for (text, expected) in RoutePointTests.routes {
            let r = RouteParser.parse(text, lookup: index)
            XCTAssertEqual(r.notes, [])
            XCTAssertFalse(r.waypoints.contains { $0.name == OldFixes.label })
            XCTAssertEqual(zip(r.waypoints, r.waypoints.dropFirst()).reduce(0) { $0 + Geo.distance($1.0.coordinate, $1.1.coordinate) }, expected, accuracy: 2)
        }
        for own in RoutePoints.all where own.kind == .fix {
            if let far = old.filter({ $0.ident == own.ident }).map({ Geo.distance($0.coordinate, own.coordinate) }).min(), far > 0.5 { print("DIFFERENT", own.ident, far) }
        }
        XCTAssertEqual(index.waypoints(ident: "BAKUP").map(\.name), ["FIX"])
        let search = Date()
        XCTAssertFalse(index.search("GOB", near: Coordinate(50, 8)).isEmpty)
        print("SEARCH", Date().timeIntervalSince(search))
        let other = RouteParser.parse("EDDF SOBRA UL607 KFT LTAI", lookup: index)
        print("OTHER", other.waypoints.map { "\($0.ident) \($0.name)" }, other.notes)
    }
}
