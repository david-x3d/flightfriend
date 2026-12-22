import Foundation

public enum FlightCategory: String, Codable, Sendable { case vfr = "VFR", mvfr = "MVFR", ifr = "IFR", lifr = "LIFR" }

/// Decoded METAR. Every value is optional because stations omit groups; the raw text is always kept.
public struct Metar: Hashable, Sendable {
    public struct Cloud: Hashable, Sendable {
        public let cover: String
        public let baseFt: Double?
    }
    public let raw: String
    public private(set) var windDirection: Double?
    public private(set) var windVariable = false
    public private(set) var windSpeed: Double?
    public private(set) var gust: Double?
    public private(set) var visibilityM: Double?
    /// The station reports "this much or more".
    public private(set) var visibilityIsMinimum = false
    public private(set) var clouds: [Cloud] = []
    public private(set) var weather: [String] = []
    public private(set) var temperature: Double?
    public private(set) var dewPoint: Double?
    public private(set) var qnhHpa: Double?
    public private(set) var isCavok = false

    public var ceilingFt: Double? {
        clouds.filter { ["BKN", "OVC", "VV"].contains($0.cover) }.compactMap(\.baseFt).min()
    }

    public var category: FlightCategory? {
        if isCavok { return .vfr }
        guard let visibilityM else { return nil }
        let miles = visibilityM / 1609.344, ceiling = ceilingFt ?? .infinity
        if miles < 1 || ceiling < 500 { return .lifr }
        if miles < 3 || ceiling < 1000 { return .ifr }
        if miles <= 5 || ceiling <= 3000 { return .mvfr }
        return .vfr
    }

    public init(_ raw: String) {
        self.raw = raw
        var whole: Double?
        for token in raw.uppercased().split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init) {
            if ["RMK", "TEMPO", "BECMG", "NOSIG"].contains(token) { break }
            defer { if !(token.count == 1 && token.first!.isNumber) { whole = nil } }
            if token == "CAVOK" {
                isCavok = true; visibilityM = 10000; visibilityIsMinimum = true
            } else if let m = RouteParser.match(token, #"^(\d{3}|VRB)(\d{2,3})(?:G(\d{2,3}))?(KT|MPS|KMH)$"#) {
                let factor = m[4] == "MPS" ? 1.943844 : m[4] == "KMH" ? 1 / 1.852 : 1
                windVariable = m[1] == "VRB"
                windDirection = Double(m[1])
                windSpeed = Double(m[2]).map { $0 * factor }
                gust = Double(m[3]).map { $0 * factor }
            } else if visibilityM == nil, windSpeed != nil, let m = RouteParser.match(token, #"^(\d{4})(?:NDV)?$"#), let v = Double(m[1]) {
                visibilityM = v == 9999 ? 10000 : v
                visibilityIsMinimum = v == 9999
            } else if let m = RouteParser.match(token, #"^([PM])?(\d+)(?:/(\d+))?SM$"#), let a = Double(m[2]) {
                visibilityM = ((whole ?? 0) + (Double(m[3]).map { a / $0 } ?? a)) * 1609.344
                visibilityIsMinimum = m[1] == "P" || token == "10SM"
            } else if token.count == 1, let v = Double(token) {
                whole = v
            } else if let m = RouteParser.match(token, #"^(FEW|SCT|BKN|OVC|VV)(\d{3}|///)?(?:CB|TCU|///)?$"#) {
                clouds.append(Cloud(cover: m[1], baseFt: Double(m[2]).map { $0 * 100 }))
            } else if temperature == nil, let m = RouteParser.match(token, #"^(M)?(\d{2})/(?:(M)?(\d{2}))?$"#), let t = Double(m[2]) {
                temperature = m[1].isEmpty ? t : -t
                dewPoint = Double(m[4]).map { m[3].isEmpty ? $0 : -$0 }
            } else if let m = RouteParser.match(token, #"^Q(\d{4})$"#) {
                qnhHpa = Double(m[1])
            } else if let m = RouteParser.match(token, #"^A(\d{4})$"#), let v = Double(m[1]) {
                qnhHpa = v / 100 * 33.86389
            } else if RouteParser.match(token, #"^(?:\+|-|VC)?(?:MI|BC|PR|DR|BL|SH|TS|FZ)?(?:DZ|RA|SN|SG|PL|GR|GS|UP|BR|FG|FU|VA|DU|SA|HZ|PO|SQ|FC|SS|DS|TS)+$"#) != nil {
                weather.append(token)
            }
        }
    }
}

public struct WeatherReport: Codable, Hashable, Identifiable, Sendable {
    public var station: String
    public var name: String?
    public var coordinate: Coordinate?
    public var metar: String?
    public var metarTime: Date?
    public var taf: String?
    public var tafTime: Date?
    public var tafEnd: Date?
    public var id: String { station }
    public var decoded: Metar? { metar.map(Metar.init) }

    public init(station: String) { self.station = station }
}

/// Client-side model for the aviationweather.gov Data API (`format=json`).
public enum AviationWeather {
    private struct MetarRow: Decodable { let icaoId: String; let obsTime: Double?; let rawOb: String?; let name: String?; let lat: Double?; let lon: Double? }
    private struct TafRow: Decodable {
        let icaoId: String; let issueTime: String?; let validTimeTo: Double?; let rawTAF: String?
        let name: String?; let lat: Double?; let lon: Double?
    }

    private static let base = "https://aviationweather.gov/api/data/"

    public static func url(_ product: String, stations: [String]) -> URL? {
        var c = URLComponents(string: base + product)
        c?.queryItems = [URLQueryItem(name: "ids", value: stations.joined(separator: ",")), URLQueryItem(name: "format", value: "json")]
        return c?.url
    }

    public static func url(_ product: String, box: BoundingBox) -> URL? {
        var c = URLComponents(string: base + product)
        let value = [box.south, box.west, box.north, box.east].map { String(format: "%.2f", $0) }.joined(separator: ",")
        c?.queryItems = [URLQueryItem(name: "bbox", value: value), URLQueryItem(name: "format", value: "json")]
        return c?.url
    }

    /// Newest report per station. An empty body means the service has no data.
    public static func merge(metars: Data, tafs: Data) throws -> [WeatherReport] {
        var reports: [String: WeatherReport] = [:]
        func coordinate(_ lat: Double?, _ lon: Double?) -> Coordinate? { lat.flatMap { a in lon.map { Coordinate(a, $0) } } }
        for row in metars.isEmpty ? [] : try JSONDecoder().decode([MetarRow].self, from: metars) {
            let time = row.obsTime.map { Date(timeIntervalSince1970: $0) }
            var r = reports[row.icaoId] ?? WeatherReport(station: row.icaoId)
            if let old = r.metarTime, let time, old >= time { continue }
            r.name = row.name; r.coordinate = coordinate(row.lat, row.lon)
            r.metar = row.rawOb; r.metarTime = time
            reports[row.icaoId] = r
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        for row in tafs.isEmpty ? [] : try JSONDecoder().decode([TafRow].self, from: tafs) {
            var r = reports[row.icaoId] ?? WeatherReport(station: row.icaoId)
            let time = row.issueTime.flatMap { iso.date(from: $0) ?? plain.date(from: $0) }
            if let old = r.tafTime, let time, old >= time { continue }
            r.name = r.name ?? row.name; r.coordinate = r.coordinate ?? coordinate(row.lat, row.lon)
            r.taf = row.rawTAF; r.tafTime = time
            r.tafEnd = row.validTimeTo.map { Date(timeIntervalSince1970: $0) }
            reports[row.icaoId] = r
        }
        return reports.values.sorted { $0.station < $1.station }
    }
}
