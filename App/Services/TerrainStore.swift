import CoreGraphics
import FlightCore
import Foundation
import ImageIO

/// Elevation tiles: downloaded countries, then the cache, then the network.
final class TerrainStore: @unchecked Sendable {
    static let folder = Storage.folder("terrain")
    static let cache: URL = Storage.directory(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("terrain"))

    private let lock = NSLock()
    private var tiles: [TileID: [Float]] = [:]
    private var order: [TileID] = []
    private var pending = Set<TileID>()
    private var failed: [TileID: Date] = [:]
    /// Increases whenever a tile arrives.
    private(set) var version = 0

    static func file(_ t: TileID, in folder: URL) -> URL { folder.appendingPathComponent("\(t.z)-\(t.x)-\(t.y).png") }

    /// Ground elevation in feet, bilinear. Nil when the tile is not loaded; it is then requested.
    func elevationFt(_ c: Coordinate) -> Double? { elevationM(c).map { $0 / 0.3048 } }

    func elevationM(_ c: Coordinate, request: Bool = true) -> Double? {
        let p = Terrain.position(c), id = Terrain.tile(at: c)
        lock.lock()
        let tile = tiles[id]
        lock.unlock()
        guard let tile else {
            if request { load(id) }
            return nil
        }
        let x = min(255, max(0, (p.x - Double(id.x)) * 256 - 0.5)), y = min(255, max(0, (p.y - Double(id.y)) * 256 - 0.5))
        let x0 = Int(x), y0 = Int(y), x1 = min(255, x0 + 1), y1 = min(255, y0 + 1)
        let fx = x - Double(x0), fy = y - Double(y0)
        let top = Double(tile[y0 * 256 + x0]) * (1 - fx) + Double(tile[y0 * 256 + x1]) * fx
        let bottom = Double(tile[y1 * 256 + x0]) * (1 - fx) + Double(tile[y1 * 256 + x1]) * fx
        return top * (1 - fy) + bottom * fy
    }

    func prefetch(around c: Coordinate, radiusNM: Double) {
        // Nearest first: only 60 tiles load at once and the ones below the aircraft matter most.
        let p = Terrain.position(c)
        func distance(_ t: TileID) -> Double { hypot(Double(t.x) + 0.5 - p.x, Double(t.y) + 0.5 - p.y) }
        for id in Terrain.tiles(in: BoundingBox(around: c, radiusNM: radiusNM)).sorted(by: { distance($0) < distance($1) }) { load(id) }
    }

    private func load(_ id: TileID) {
        lock.lock()
        defer { lock.unlock() }
        guard tiles[id] == nil, !pending.contains(id), pending.count < 60 else { return }
        if let f = failed[id], Date().timeIntervalSince(f) < 20 { return }
        pending.insert(id)
        Task.detached(priority: .userInitiated) { [self] in
            let data = await Self.data(id)
            finish(id, data.flatMap(Self.decode))
        }
    }

    private func finish(_ id: TileID, _ heights: [Float]?) {
        lock.lock()
        defer { lock.unlock() }
        pending.remove(id)
        guard let heights else { failed[id] = Date(); return }
        tiles[id] = heights
        order.append(id)
        if order.count > 160 { tiles[order.removeFirst()] = nil }
        version += 1
    }

    private static func data(_ id: TileID) async -> Data? {
        for f in [folder, cache] {
            if let data = try? Data(contentsOf: file(id, in: f)) { return data }
        }
        // Without a network every try would only wake the radio.
        guard Connection.shared.isOnline, let data = try? await Network.data(Terrain.url(id)), !data.isEmpty else { return nil }
        try? data.write(to: file(id, in: cache))
        return data
    }

    /// Reads raw pixel bytes. Drawing into a context would apply color matching and change heights.
    static func decode(_ png: Data) -> [Float]? {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width == 256, image.height == 256, image.bitsPerComponent == 8, image.bitsPerPixel >= 24,
              let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return nil }
        let step = image.bitsPerPixel / 8, row = image.bytesPerRow
        guard CFDataGetLength(data) >= row * 255 + 256 * step else { return nil }
        var rgba = [UInt8](repeating: 0, count: 256 * 256 * 4)
        for y in 0..<256 {
            for x in 0..<256 {
                let s = y * row + x * step, d = (y * 256 + x) * 4
                rgba[d] = bytes[s]; rgba[d + 1] = bytes[s + 1]; rgba[d + 2] = bytes[s + 2]
            }
        }
        return Terrain.decode(rgba: rgba)
    }
}
