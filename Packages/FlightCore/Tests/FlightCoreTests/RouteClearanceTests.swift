import XCTest
@testable import FlightCore

final class RouteClearanceTests: XCTestCase {
    private func check(_ values: [(Double, Double, Double?)]) -> RouteClearance {
        RouteClearance(samples: values.map { .init(distance: $0.0, altitudeFt: $0.1, groundFt: $0.2) }, routeDistance: 100)
    }

    func testClearRoute() {
        let c = check([(10, 5000, 1000), (50, 5000, 4000), (90, 5000, 500)])
        XCTAssertNil(c.low); XCTAssertNil(c.impact)
    }

    func testLowBeforeImpact() {
        let c = check([(10, 5000, 1000), (40, 5000, 4500), (50, 5000, 5200), (60, 5000, 6000)])
        XCTAssertEqual(c.low, 40); XCTAssertEqual(c.impact, 50)
    }

    func testAirportSurroundingsAreIgnored() {
        let c = check([(1, 500, 600), (4, 900, 500), (96, 900, 500), (99, 500, 600)])
        XCTAssertNil(c.low); XCTAssertNil(c.impact)
        XCTAssertEqual(check([(97, 3000, 5000)]).impact, 97)
    }

    func testMissingTerrainIsNoWarning() {
        let c = check([(50, 5000, nil)])
        XCTAssertNil(c.low); XCTAssertNil(c.impact)
    }
}
