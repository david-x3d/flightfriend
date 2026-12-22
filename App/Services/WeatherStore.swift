import FlightCore
import Foundation
import Observation

@MainActor @Observable
final class WeatherStore {
    private(set) var reports: [String: WeatherReport] = [:]
    /// Nearest reporting station for airports that have none of their own.
    private(set) var nearest: [String: String] = [:]
    private(set) var updated: Date?
    private(set) var isLoading = false
    private(set) var error: String?

    init() {
        reports = Storage.load([String: WeatherReport].self, "weather.json") ?? [:]
        nearest = Storage.load([String: String].self, "weather-nearest.json") ?? [:]
        updated = Storage.defaults.object(forKey: "weatherUpdated") as? Date
    }

    func report(for ident: String) -> WeatherReport? { reports[ident] ?? nearest[ident].flatMap { reports[$0] } }

    func refresh(_ airports: [Waypoint]) async {
        guard !isLoading, !airports.isEmpty else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let ids = Array(Set(airports.map(\.ident).filter { $0.count == 4 }))
            if !ids.isEmpty { try await merge(metar: AviationWeather.url("metar", stations: ids), taf: AviationWeather.url("taf", stations: ids)) }
            for a in airports where reports[a.ident]?.metar == nil {
                let box = BoundingBox(around: a.coordinate, radiusNM: 45)
                let found = try await merge(metar: AviationWeather.url("metar", box: box), taf: AviationWeather.url("taf", box: box))
                let best = found.filter { $0.metar != nil && $0.coordinate != nil }
                    .min { Geo.distance($0.coordinate!, a.coordinate) < Geo.distance($1.coordinate!, a.coordinate) }
                nearest[a.ident] = best?.station
            }
            updated = Date()
            error = nil
            Storage.defaults.set(updated, forKey: "weatherUpdated")
            Storage.save(reports, "weather.json")
            Storage.save(nearest, "weather-nearest.json")
        } catch is CancellationError {
        } catch { self.error = ServiceError.text(error) }
    }

    @discardableResult
    private func merge(metar: URL?, taf: URL?) async throws -> [WeatherReport] {
        async let m = Network.data(metar)
        async let t = Network.data(taf)
        let list = try AviationWeather.merge(metars: await m, tafs: await t)
        for r in list { reports[r.station] = r }
        return list
    }
}

@MainActor @Observable
final class NotamStore {
    struct Entry: Codable { var updated: Date; var notams: [Notam] }
    private(set) var entries: [String: Entry] = [:]
    private(set) var isLoading = false
    private(set) var error: String?
    private(set) var hasLogin = false
    /// The user does not want NOTAMs. Entering a login in the settings still turns them on.
    var isSetupHidden = Storage.defaults.bool(forKey: "notamSetupHidden") { didSet { Storage.defaults.set(isSetupHidden, forKey: "notamSetupHidden") } }
    @ObservationIgnored private var token: (value: String, expires: Date)?

    init() {
        entries = Storage.load([String: Entry].self, "notams.json") ?? [:]
        reloadLogin()
    }

    func reloadLogin() {
        hasLogin = !Keychain.read(.autorouterUser).isEmpty && !Keychain.read(.autorouterPassword).isEmpty
        token = nil
        error = nil
    }

    /// Notices valid at any time in the window, critical ones first.
    func notams(_ ident: String, from: Date, to: Date) -> [Notam] {
        (entries[ident]?.notams ?? []).filter { $0.isActive(from: from, to: to) }
            .sorted { ($0.category.isCritical ? 0 : 1, $1.start) < ($1.category.isCritical ? 0 : 1, $0.start) }
    }

    func refresh(_ idents: [String], from: Date, to: Date) async {
        let ids = Array(Set(idents.filter { $0.count == 4 }))
        guard hasLogin, !isLoading, !ids.isEmpty else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let bearer = try await login()
            var all: [Notam] = [], total = 1
            while all.count < total, all.count < 1000 {
                guard let url = Autorouter.url(airports: ids, from: from, to: to, offset: all.count) else { throw ServiceError.badResponse }
                var request = URLRequest(url: url)
                request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
                let page = try Autorouter.decode(try await Network.data(request))
                if page.notams.isEmpty { break }
                all += page.notams
                total = page.total
            }
            for id in ids { entries[id] = Entry(updated: Date(), notams: all.filter { $0.locations.contains(id) }) }
            error = nil
            Storage.save(entries, "notams.json")
        } catch is CancellationError {
        } catch ServiceError.badKey { error = ServiceError.badLogin.message
        } catch is DecodingError { error = ServiceError.badResponse.message
        } catch { self.error = ServiceError.text(error) }
    }

    /// Request to the same service for other documents of the account.
    func data(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("Bearer \(try await login())", forHTTPHeaderField: "Authorization")
        do { return try await Network.data(request) } catch ServiceError.badKey { throw ServiceError.badLogin }
    }

    private func login() async throws -> String {
        if let token, token.expires > Date() { return token.value }
        var request = URLRequest(url: Autorouter.tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Autorouter.tokenBody(user: Keychain.read(.autorouterUser), password: Keychain.read(.autorouterPassword))
        do {
            let t = try JSONDecoder().decode(Autorouter.Token.self, from: try await Network.data(request))
            token = (t.access_token, Date().addingTimeInterval(t.expires_in - 60))
            return t.access_token
        } catch ServiceError.server(400) { throw ServiceError.badLogin }
    }
}
