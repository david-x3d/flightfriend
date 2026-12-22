import Foundation

/// Time zones of the bundled airports. Nil means unknown, never a guess from the longitude.
public struct AirportZones: Sendable {
    private var airports: [Substring: Substring] = [:]
    private var countries: [Substring: Substring] = [:]
    public init() {}

    /// Reads the file made by `scripts/make_zones.py`.
    public init(_ text: String) {
        for line in text.split(separator: "\n") {
            let f = line.split(separator: "\t")
            guard f.count == 3 else { continue }
            if f[0] == "C" { countries[f[1]] = f[2] } else { for ident in f[2].split(separator: " ") { airports[ident] = f[1] } }
        }
    }

    /// `country` helps with airfields that are not in the list, when the whole country has the same time.
    public func zone(ident: String?, country: String?) -> TimeZone? {
        let name = ident.flatMap { airports[Substring($0)] } ?? country.flatMap { countries[Substring($0)] }
        return name.flatMap { TimeZone(identifier: String($0)) }
    }
}
