import FlightCore
import Foundation
import Observation
import SQLite3

/// Airport charts as PDF files on the device, so they open without a connection.
@MainActor @Observable
final class ChartStore {
    struct Listing: Codable { var updated: Date; var charts: [AirportChart] }
    /// Charts offered for an airport, as of the last lookup.
    private(set) var listings: [String: Listing] = [:]
    /// Charts stored on the device.
    private(set) var stored: [String: AirportChart] = [:]
    private(set) var loading: Set<String> = []
    private(set) var error: String?
    @ObservationIgnored private let folder = Storage.folder("charts")

    init() {
        listings = Storage.load([String: Listing].self, "chart-listings.json") ?? [:]
        stored = (Storage.load([String: AirportChart].self, "charts.json") ?? [:]).filter { FileManager.default.fileExists(atPath: url($0.value).path) }
        Storage.excludeFromBackup(folder)
    }

    func url(_ c: AirportChart) -> URL { folder.appendingPathComponent(c.id + ".pdf") }

    func charts(_ airport: String) -> [AirportChart] {
        let offered = listings[airport]?.charts ?? []
        let ids = Set(offered.map(\.id))
        return offered + stored.values.filter { $0.airport == airport && !ids.contains($0.id) }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// The publisher gives a changed chart a new number. A stored one that is no longer listed has been replaced.
    func isOutdated(_ c: AirportChart) -> Bool {
        guard c.category != .own, let listing = listings[c.airport], !listing.charts.isEmpty else { return false }
        return !listing.charts.contains { $0.id == c.id }
    }

    func isComplete(_ airport: String) -> Bool {
        // Without a list from autorouter, the user's own PDF files count.
        guard let l = listings[airport], !l.charts.isEmpty else { return stored.values.contains { $0.airport == airport } }
        return l.charts.allSatisfy { stored[$0.id] != nil }
    }

    func refreshList(_ airport: String, login: NotamStore) async {
        guard login.hasLogin, let url = Autorouter.chartsURL(airport: airport), loading.insert(airport).inserted else { return }
        defer { loading.remove(airport) }
        do {
            let charts = try Autorouter.decodeCharts(try await login.data(url), airport: airport)
            listings[airport] = Listing(updated: Date(), charts: charts)
            Storage.save(listings, "chart-listings.json")
            error = nil
        } catch is CancellationError {
        } catch ServiceError.server(404) {
            listings[airport] = Listing(updated: Date(), charts: [])
        } catch is DecodingError { error = ServiceError.badResponse.message
        } catch { self.error = ServiceError.text(error) }
    }

    func download(_ c: AirportChart, login: NotamStore) async {
        guard stored[c.id] == nil, let source = Autorouter.chartURL(id: c.id), loading.insert(c.id).inserted else { return }
        defer { loading.remove(c.id) }
        do {
            let data = try await login.data(source)
            guard data.starts(with: Data("%PDF".utf8)) else { throw ServiceError.badResponse }
            try data.write(to: url(c), options: .atomic)
            stored[c.id] = c
            save()
            error = nil
        } catch is CancellationError {
        } catch { self.error = ServiceError.text(error) }
    }

    /// Fetches the list and every chart that is not on the device yet.
    func downloadAll(_ airport: String, login: NotamStore) async {
        await refreshList(airport, login: login)
        for c in listings[airport]?.charts ?? [] where stored[c.id] == nil {
            if Task.isCancelled || error != nil { return }
            await download(c, login: login)
        }
    }

    /// Adds PDF files of the user, for example from the free DFS AIP.
    /// Takes over copies made by `FilePicker`.
    func add(_ files: [URL], airport: String) {
        error = nil
        for file in files {
            defer { try? FileManager.default.removeItem(at: file) }
            let c = AirportChart(id: UUID().uuidString, airport: airport, title: file.deletingPathExtension().lastPathComponent, category: .own)
            guard let data = try? Data(contentsOf: file), data.starts(with: Data("%PDF".utf8)), (try? data.write(to: url(c), options: .atomic)) != nil else {
                error = L("charts_bad_file", file.lastPathComponent)
                continue
            }
            stored[c.id] = c
        }
        save()
    }

    func report(_ message: String) { error = message }

    func delete(_ c: AirportChart) {
        try? FileManager.default.removeItem(at: url(c))
        stored[c.id] = nil
        save()
    }

    private func save() { Storage.save(stored, "charts.json") }
}

/// Chart files in MBTiles format that the user adds, shown on the moving map.
@MainActor @Observable
final class OverlayStore {
    struct Overlay: Codable, Hashable, Identifiable {
        var id = UUID()
        var name: String
        var isOn = true
        var file: String { id.uuidString + ".mbtiles" }
    }
    private(set) var overlays: [Overlay] = []
    private(set) var error: String?
    private(set) var isAdding = false
    @ObservationIgnored private let folder = Storage.folder("overlays")

    init() {
        overlays = Storage.load([Overlay].self, "overlays.json") ?? []
        Storage.excludeFromBackup(folder)
    }

    func url(_ o: Overlay) -> URL { folder.appendingPathComponent(o.file) }

    func report(_ message: String) { error = message }

    /// Takes over a copy made by `FilePicker`. These files can be several gigabytes, so it is moved, not copied again.
    func add(_ file: URL) async {
        isAdding = true
        defer { isAdding = false }
        let o = Overlay(name: file.deletingPathExtension().lastPathComponent), target = url(o)
        let isGood = await Task.detached { () -> Bool in
            defer { try? FileManager.default.removeItem(at: file) }
            guard let handle = try? FileHandle(forReadingFrom: file), let head = try? handle.read(upToCount: 15), head == Data("SQLite format 3".utf8) else { return false }
            guard (try? FileManager.default.moveItem(at: file, to: target)) != nil else { return false }
            if Self.hasImages(target) { return true }
            try? FileManager.default.removeItem(at: target)
            return false
        }.value
        error = isGood ? nil : L("overlay_bad_file", file.lastPathComponent)
        guard isGood else { return }
        overlays.append(o)
        save()
    }

    /// Vector tiles would need their own style, so only PNG, JPEG and WebP are accepted.
    nonisolated private static func hasImages(_ file: URL) -> Bool {
        var db: OpaquePointer?, query: OpaquePointer?
        defer { sqlite3_finalize(query); sqlite3_close(db) }
        guard sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              sqlite3_prepare_v2(db, "SELECT tile_data FROM tiles LIMIT 1", -1, &query, nil) == SQLITE_OK, sqlite3_step(query) == SQLITE_ROW,
              let bytes = sqlite3_column_blob(query, 0) else { return false }
        let head = Data(bytes: bytes, count: min(4, Int(sqlite3_column_bytes(query, 0))))
        return head.starts(with: [0x89, 0x50, 0x4E, 0x47]) || head.starts(with: [0xFF, 0xD8]) || head.starts(with: Data("RIFF".utf8))
    }

    func toggle(_ o: Overlay) {
        guard let i = overlays.firstIndex(where: { $0.id == o.id }) else { return }
        overlays[i].isOn.toggle()
        save()
    }

    func delete(_ o: Overlay) {
        try? FileManager.default.removeItem(at: url(o))
        overlays.removeAll { $0.id == o.id }
        save()
    }

    private func save() { Storage.save(overlays, "overlays.json") }
}
