import Foundation

/// One chart of an airport, either from the AIP or added by the user.
public struct AirportChart: Codable, Hashable, Identifiable, Sendable {
    public enum Category: String, Codable, CaseIterable, Sendable { case approach, departure, arrival, vfr, airport, own }
    public var id: String
    public var airport: String
    public var title: String
    public var category: Category
    public init(id: String, airport: String, title: String, category: Category) {
        self.id = id; self.airport = airport; self.title = title; self.category = category
    }
}

/// AIP airport charts that autorouter offers its users from the European AIS Database.
public extension Autorouter {
    private struct Document: Decodable { let docid: Int64; let heading: String?; let filename: String? }
    private struct Listing: Decodable {
        let icao: String
        let Airport, Arrival, Departure, Approach, VFR: [Document]?
    }

    static func chartsURL(airport: String) -> URL? {
        guard airport.count == 4, airport.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        return URL(string: "https://api.autorouter.aero/v1.0/pams/airport/\(airport)")
    }

    static func chartURL(id: String) -> URL? {
        guard !id.isEmpty, id.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return URL(string: "https://api.autorouter.aero/v1.0/pams/id/\(id)")
    }

    static func decodeCharts(_ data: Data, airport: String) throws -> [AirportChart] {
        try JSONDecoder().decode([Listing].self, from: data).filter { $0.icao == airport }.flatMap { a in
            [(AirportChart.Category.approach, a.Approach), (.departure, a.Departure), (.arrival, a.Arrival), (.vfr, a.VFR), (.airport, a.Airport)].flatMap { category, documents in
                (documents ?? []).map { d in
                    // Every heading repeats "AD 2 EDTY", which only hides the useful part.
                    let heading = (d.heading ?? d.filename ?? "\(d.docid)").replacingOccurrences(of: "AD 2 \(airport)", with: "").trimmingCharacters(in: .whitespaces)
                    return AirportChart(id: "\(d.docid)", airport: airport, title: heading.isEmpty ? "AD 2 \(airport)" : heading, category: category)
                }
            }
        }
    }
}
