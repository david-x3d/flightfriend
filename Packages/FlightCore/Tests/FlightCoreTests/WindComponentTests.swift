import XCTest
@testable import FlightCore

final class WindComponentTests: XCTestCase {
    func testHeadAndCrosswind() {
        let straight = Wind.components(heading: 90, windFrom: 90, windSpeed: 10)
        XCTAssertEqual(straight.head, 10, accuracy: 1e-9)
        XCTAssertEqual(straight.cross, 0, accuracy: 1e-9)
        let right = Wind.components(heading: 350, windFrom: 20, windSpeed: 20)
        XCTAssertEqual(right.head, 17.32, accuracy: 0.01)
        XCTAssertEqual(right.cross, 10, accuracy: 0.01)
        let tail = Wind.components(heading: 180, windFrom: 330, windSpeed: 10)
        XCTAssertEqual(tail.head, -8.66, accuracy: 0.01)
        XCTAssertEqual(tail.cross, 5, accuracy: 0.01)
    }
}
