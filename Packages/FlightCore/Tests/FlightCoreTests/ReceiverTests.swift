import XCTest
@testable import FlightCore

final class ReceiverTests: XCTestCase {
    private let glider = GDL90.Target(address: 0x3D_7E7D, coordinate: Coordinate(48.123, -9.456), pressureAltitudeFt: 4500, track: 90, groundSpeed: 97, verticalSpeed: -640, callsign: "DEABC")

    /// Bytes worked out by hand from the Stratux source, independent of the encoder.
    func testKnownBytes() {
        // Stratux heartbeat with a valid position at 00:00Z.
        XCTAssertEqual(GDL90.decode(GDL90.frame([0x00, 0x91, 0x01, 0, 0, 0, 0])), [.heartbeat(gpsValid: true)])
        // CRC-16 with polynomial 0x1021 and no augmentation: the first byte passes through unchanged.
        XCTAssertEqual(GDL90.checksum([0x01]), 0x0001)
        XCTAssertEqual(GDL90.checksum([0x01, 0x00]), 0x0100)
        XCTAssertEqual(GDL90.checksum([0x01, 0x00, 0x00]), 0x1021)
        var m: [UInt8] = [0x14, 0x00, 0xAB, 0x45, 0x49, 0x1F, 0xEF, 0x15, 0xA8, 0x89, 0x78, 0x0F, 0x09, 0xA9, 0x07, 0xB0, 0x01, 0x20, 0x01]
        m += Array("N825V".utf8) + [0x20, 0x20, 0x20, 0x00]
        guard case .traffic(let t)? = GDL90.decode(GDL90.frame(m)).first else { return XCTFail("no traffic") }
        XCTAssertEqual(t.address, 0xAB4549)
        XCTAssertEqual(t.coordinate.latitude, 44.90708, accuracy: 0.0001)
        XCTAssertEqual(t.coordinate.longitude, -122.99488, accuracy: 0.0001)
        XCTAssertEqual(t.pressureAltitudeFt, 5000)
        XCTAssertEqual(t.groundSpeed, 123)
        XCTAssertEqual(t.verticalSpeed, 64)
        XCTAssertEqual(t.track, 45)
        XCTAssertEqual(t.nic, 10); XCTAssertEqual(t.nacp, 9)
        XCTAssertTrue(t.isAirborne); XCTAssertFalse(t.isAlerted)
        XCTAssertEqual(t.callsign, "N825V")
    }

    /// The address contains both control bytes, so this also covers escaping.
    func testRoundTrip() {
        guard case .traffic(let t)? = GDL90.decode(GDL90.encode(.traffic(glider))).first else { return XCTFail("no traffic") }
        XCTAssertEqual(t.address, glider.address)
        XCTAssertEqual(t.coordinate.latitude, 48.123, accuracy: 0.00002)
        XCTAssertEqual(t.coordinate.longitude, -9.456, accuracy: 0.00002)
        XCTAssertEqual(t.verticalSpeed, -640)
        XCTAssertEqual(t.callsign, "DEABC")
        let all: [GDL90.Message] = [.heartbeat(gpsValid: false), .ownshipAltitude(feet: -120, accuracyM: 10), .ownshipAltitude(feet: 9500, accuracyM: nil),
                                    .device(name: "Stratux", altitudeIsMSL: true), .attitude(Attitude(pitch: -3.2, bank: 21.5))]
        XCTAssertEqual(all.flatMap { GDL90.decode(GDL90.encode($0)) }, all)
        XCTAssertEqual(GDL90.decode(all.reduce(Data()) { $0 + GDL90.encode($1) }), all)
    }

    func testUnknownValuesStayUnknown() {
        var t = glider
        t.pressureAltitudeFt = nil; t.track = nil; t.groundSpeed = nil; t.verticalSpeed = nil
        guard case .traffic(let d)? = GDL90.decode(GDL90.encode(.traffic(t))).first else { return XCTFail("no traffic") }
        XCTAssertNil(d.pressureAltitudeFt); XCTAssertNil(d.track); XCTAssertNil(d.groundSpeed); XCTAssertNil(d.verticalSpeed)
        XCTAssertEqual(GDL90.decode(GDL90.frame([0x65, 1, 0x7F, 0xFF, 0x7F, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF])), [])
    }

    func testDamagedDataIsDropped() {
        var d = GDL90.encode(.traffic(glider))
        d[8] ^= 0x01
        XCTAssertEqual(GDL90.decode(d), [])
        XCTAssertEqual(GDL90.decode(Data([0x7E, 0x14, 0x7D, 0x7E])), [])
        XCTAssertEqual(GDL90.decode(GDL90.frame([0x14, 1, 2])), [])
        for n in 0..<200 { _ = GDL90.decode(Data((0..<n).map { UInt8(truncatingIfNeeded: $0 * 37 + n) })) }
    }

    private let own = Coordinate(48, 10), now = Date(timeIntervalSince1970: 1_800_000_000)

    private func picture(_ distance: Double, _ altitude: Double?, alerted: Bool = false, airborne: Bool = true, own pressure: Double? = 5000) -> Traffic? {
        var p = TrafficPicture()
        p.update(GDL90.Target(address: 1, isAlerted: alerted, coordinate: Geo.destination(own, bearing: 45, distance: distance), pressureAltitudeFt: altitude, isAirborne: airborne, track: nil, groundSpeed: nil), at: now)
        return p.traffic(around: own, pressureAltitudeFt: pressure, ownAddress: nil, now: now).first
    }

    func testThreatLevels() {
        XCTAssertEqual(picture(0.8, 5300)?.threat, .close)
        XCTAssertEqual(picture(0.8, 5800)?.threat, .near)
        XCTAssertEqual(picture(2.5, 5800)?.threat, .near)
        XCTAssertEqual(picture(2.5, 5800, alerted: true)?.threat, .close)
        XCTAssertEqual(picture(2.5, 6500)?.threat, Traffic.Threat.none)
        XCTAssertEqual(picture(5, 5000)?.threat, Traffic.Threat.none)
        XCTAssertEqual(picture(0.3, 5000, airborne: false)?.threat, Traffic.Threat.none)
        XCTAssertEqual(picture(0.8, nil)?.threat, .close, "unknown altitude must not hide traffic")
        XCTAssertEqual(picture(0.8, 9000, own: nil)?.threat, .close)
    }

    func testLabels() {
        XCTAssertEqual(picture(2, 5510)?.altitudeLabel, "+05")
        XCTAssertEqual(picture(2, 3800)?.altitudeLabel, "−12")
        XCTAssertEqual(picture(2, nil)?.altitudeLabel, "")
        XCTAssertEqual(picture(2, 5500, own: nil)?.altitudeLabel, "")
    }

    func testAgingAndOwnEcho() {
        var p = TrafficPicture()
        p.update(glider, at: now)
        XCTAssertEqual(p.traffic(around: nil, pressureAltitudeFt: nil, ownAddress: 0x3D7E7D, now: now).count, 0)
        XCTAssertEqual(p.traffic(around: nil, pressureAltitudeFt: nil, ownAddress: 0x123456, now: now.addingTimeInterval(19)).count, 1)
        XCTAssertEqual(p.traffic(around: nil, pressureAltitudeFt: nil, ownAddress: nil, now: now.addingTimeInterval(21)).count, 0)
        var id = Aircraft.Identity()
        id.modeS = "3D7E7D"
        XCTAssertEqual(id.modeSAddress, 0x3D7E7D)
        id.modeS = "XYZ"
        XCTAssertNil(id.modeSAddress)
    }

    func testChartList() throws {
        let json = #"""
        [{"icao":"EDTY","name":"Schwabisch Hall","Airport":[{"docid":400000000095799,"heading":"AD 2 EDTY","filename":"ED_AD_2_EDTY_en.pdf","authority":"EDC","language":"EN"}],
        "Arrival":[],"Departure":[{"docid":400000000032780,"heading":"AD 2 EDTY 5-7-1 Standard Departure Routes - Instrument (SID) RWY 10\/28","filename":"x.pdf"}],
        "Approach":[{"docid":400000000095756,"heading":"AD 2 EDTY 4-2-1 Instrument Approach Chart - ICAO ILS or LOC RWY 28"}],"VFR":[]}]
        """#
        let charts = try Autorouter.decodeCharts(Data(json.utf8), airport: "EDTY")
        XCTAssertEqual(charts.map(\.category), [.approach, .departure, .airport])
        XCTAssertEqual(charts[0].title, "4-2-1 Instrument Approach Chart - ICAO ILS or LOC RWY 28")
        XCTAssertEqual(charts[0].id, "400000000095756")
        XCTAssertEqual(charts[2].title, "AD 2 EDTY")
        XCTAssertNil(Autorouter.chartsURL(airport: "../x"))
        XCTAssertNil(Autorouter.chartURL(id: "../../user"))
    }
}
