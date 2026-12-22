import FlightCore
import Foundation
import MapLibre
import Observation

/// Downloads detailed data per country. The coarse world always stays available.
@MainActor @Observable
final class DownloadManager {
    struct Record: Codable, Hashable {
        var updated: Date
        var hasNavData = false
        var terrainTiles = 0
        var hasMap = false
        var bytes: Int64 = 0
    }
    struct Job: Hashable {
        enum Step: String { case navData, terrain, map }
        var step: Step
        var fraction: Double
    }

    private(set) var records: [String: Record] = [:]
    private(set) var jobs: [String: Job] = [:]
    private(set) var errors: [String: String] = [:]
    private(set) var countries: [CountryData] = []
    /// Tile URL template the downloaded base map was made with.
    private(set) var pinnedTiles: String?

    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]
    private static let maxMapZoom = 10.0

    init() {
        records = Storage.load([String: Record].self, "downloads.json") ?? [:]
        pinnedTiles = Storage.defaults.string(forKey: "pinnedTiles")
    }

    nonisolated static func navFile(_ country: String) -> String { "nav-\(country).json" }

    func loadCountries() async {
        let names = records.filter(\.value.hasNavData).keys.map { $0 }
        countries = await Task.detached { names.compactMap { Storage.load(CountryData.self, DownloadManager.navFile($0)) } }.value
    }

    /// Rough size from typical tile sizes, shown before the download.
    nonisolated static func estimate(_ country: WorldData.Country) -> Int64 {
        Int64(country.tiles.count) * 190_000
    }

    func start(_ country: WorldData.Country) {
        guard jobs[country.id] == nil else { return }
        errors[country.id] = nil
        jobs[country.id] = Job(step: .navData, fraction: 0)
        tasks[country.id] = Task { await run(country) }
    }

    func cancel(_ id: String) {
        tasks[id]?.cancel()
        tasks[id] = nil
        jobs[id] = nil
    }

    private func run(_ country: WorldData.Country) async {
        let id = country.id
        var record = records[id] ?? Record(updated: Date())
        var problems: [String] = []
        do {
            do {
                let data = try await navData(id)
                Storage.save(data, Self.navFile(id))
                record.hasNavData = true
                countries.removeAll { $0.country == id }
                countries.append(data)
            } catch let error as ServiceError { problems.append(L("dl_step_navData") + ": " + error.message)
            } catch is DecodingError { problems.append(L("dl_step_navData") + ": " + ServiceError.badResponse.message) }

            record.terrainTiles = try await terrain(country)
            jobs[id] = Job(step: .map, fraction: 0)
            let isMapNew = try await map(country)
            record.hasMap = record.hasMap || isMapNew
            if !isMapNew { problems.append(L("dl_step_map") + ": " + ServiceError.offline.message) }
        } catch let error as ServiceError { problems.append(error.message)
        } catch { // Cancelled: keep what is complete.
            if records[id] != nil || record.hasNavData { save(id, record) }
            return
        }
        if problems.isEmpty { record.updated = Date() }
        save(id, record)
        errors[id] = problems.isEmpty ? nil : problems.joined(separator: "\n")
        jobs[id] = nil
        tasks[id] = nil
    }

    private func save(_ id: String, _ record: Record) {
        var record = record
        let nav = Storage.root.appendingPathComponent(Self.navFile(id))
        record.bytes = Int64((try? nav.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) + Int64(record.terrainTiles) * 95_000
        if let pack = Self.packs(id).last { record.bytes += Int64(pack.progress.countOfBytesCompleted) }
        records[id] = record
        Storage.save(records, "downloads.json")
        onChange?()
    }

    private func navData(_ country: String) async throws -> CountryData {
        let key = Keychain.read(.openAIP)
        guard !key.isEmpty else { throw ServiceError.missingKey }
        var data = CountryData(country: country, updated: Date())
        func all<T>(_ endpoint: String, _ index: Double, _ decode: (Data) throws -> (items: [T], next: Int?)) async throws -> [T] {
            var items: [T] = [], page = 1
            while true {
                guard let url = OpenAIP.url(endpoint, country: country, page: page) else { throw ServiceError.badResponse }
                var request = URLRequest(url: url)
                request.setValue(key, forHTTPHeaderField: OpenAIP.keyHeader)
                let result = try decode(try await Network.data(request))
                items += result.items
                jobs[country]?.fraction = (index + 1) / 5
                guard let next = result.next, next > page else { return items }
                page = next
            }
        }
        data.airports = try await all("airports", 0, OpenAIP.airports)
        data.airspaces = try await all("airspaces", 1, OpenAIP.airspaces)
        data.navaids = try await all("navaids", 2, OpenAIP.navaids)
        data.reportingPoints = try await all("reporting-points", 3, OpenAIP.reportingPoints)
        data.obstacles = try await all("obstacles", 4, OpenAIP.obstacles)
        return data
    }

    private func terrain(_ country: WorldData.Country) async throws -> Int {
        let id = country.id
        jobs[id] = Job(step: .terrain, fraction: 0)
        let tiles = await Task.detached { country.tiles }.value
        try await Self.loadTerrain(tiles) { self.jobs[id]?.fraction = $0 }
        return tiles.count
    }

    /// Tiles that are already on the device are skipped.
    static func loadTerrain(_ tiles: [TileID], progress: (Double) -> Void = { _ in }) async throws {
        Storage.excludeFromBackup(TerrainStore.folder)
        var done = 0
        try await withThrowingTaskGroup(of: Void.self) { group in
            var next = tiles.makeIterator()
            func add() {
                guard let t = next.next() else { return }
                group.addTask {
                    let file = TerrainStore.file(t, in: TerrainStore.folder)
                    if FileManager.default.fileExists(atPath: file.path) { return }
                    let data = try await Network.data(Terrain.url(t))
                    guard TerrainStore.decode(data) != nil else { throw ServiceError.badResponse }
                    try data.write(to: file, options: .atomic)
                }
            }
            for _ in 0..<8 { add() }
            while try await group.next() != nil {
                done += 1
                progress(Double(done) / Double(max(1, tiles.count)))
                add()
            }
        }
    }

    private static func packs(_ id: String) -> [MLNOfflinePack] {
        (MLNOfflineStorage.shared.packs ?? []).filter { String(decoding: $0.context, as: UTF8.self) == id }
    }

    /// The map that is already there stays in use until the new one is complete.
    private func map(_ country: WorldData.Country) async throws -> Bool {
        let id = country.id, old = Self.packs(id)
        guard let template = await MapStyle.fetchTemplate() else { return false }
        var isComplete = false
        let polygons = country.rings.map { ring in
            var c = ring.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
            return MLNPolygon(coordinates: &c, count: UInt(c.count))
        }
        let region = MLNShapeOfflineRegion(styleURL: MapStyle.packStyle, shape: MLNMultiPolygon(polygons: polygons),
                                           fromZoomLevel: 0, toZoomLevel: Self.maxMapZoom)
        let pack: MLNOfflinePack? = await withCheckedContinuation { done in
            MLNOfflineStorage.shared.addPack(for: region, withContext: Data(id.utf8)) { pack, _ in done.resume(returning: pack) }
        }
        guard let pack else { return false }
        defer {
            // A first download that stops halfway keeps its tiles, so the next try goes faster.
            for unused in isComplete ? old : old.isEmpty ? [] : [pack] { MLNOfflineStorage.shared.removePack(unused) { _ in } }
        }
        pack.resume()
        // Give up when nothing has arrived for a minute.
        var last: UInt64 = 0, idle = 0
        while pack.state != .complete {
            do { try await Task.sleep(for: .seconds(0.5)) } catch {
                pack.suspend()
                throw error
            }
            pack.requestProgress()
            let p = pack.progress
            jobs[id]?.fraction = p.countOfResourcesExpected > 0 ? Double(p.countOfResourcesCompleted) / Double(p.countOfResourcesExpected) : 0
            idle = p.countOfResourcesCompleted == last ? idle + 1 : 0
            last = p.countOfResourcesCompleted
            if idle > 120 { return false }
        }
        isComplete = true
        if let before = pinnedTiles, before != template {
            // The map shows one edition at a time. Countries from an older edition are offered for download again.
            for other in records.keys where other != id { records[other]?.hasMap = false }
        }
        pinnedTiles = template
        Storage.defaults.set(template, forKey: "pinnedTiles")
        return true
    }

    func delete(_ country: WorldData.Country, all: [WorldData.Country]) {
        let id = country.id
        cancel(id)
        Storage.delete(Self.navFile(id))
        records[id] = nil
        errors[id] = nil
        countries.removeAll { $0.country == id }
        Storage.save(records, "downloads.json")
        Self.packs(id).forEach { MLNOfflineStorage.shared.removePack($0) { _ in } }
        let others = all.filter { records[$0.id] != nil }
        Task.detached {
            // Border tiles may belong to a neighbor that is still installed.
            let keep = Set(others.flatMap(\.tiles))
            for t in country.tiles where !keep.contains(t) { try? FileManager.default.removeItem(at: TerrainStore.file(t, in: TerrainStore.folder)) }
        }
        onChange?()
    }
}
