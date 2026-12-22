import CryptoKit
import FlightCore
import Foundation

/// The waypoints from 2013. They are loaded once from FlightGear and then stay on the device.
@MainActor @Observable
final class OldFixStore {
    private(set) var fixes: [Waypoint] = []
    private(set) var isLoading = false
    private(set) var error: String?
    @ObservationIgnored var onChange: (() -> Void)?
    private nonisolated static let file = Storage.root.appendingPathComponent("fixes-2013.dat")

    func load() async {
        fixes = await Task.detached { (try? Data(contentsOf: Self.file)).map(OldFixes.parse) ?? [] }.value
    }

    func download() async {
        guard !isLoading else { return }
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            let data = try await Network.data(OldFixes.url)
            fixes = try await Task.detached { try Self.unpack(data) }.value
            onChange?()
        } catch is CancellationError {} catch { self.error = ServiceError.text(error) }
    }

    func delete() {
        try? FileManager.default.removeItem(at: Self.file)
        fixes = []
        onChange?()
    }

    /// Stores the file only when it is complete and readable.
    private nonisolated static func unpack(_ data: Data) throws -> [Waypoint] {
        guard SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == OldFixes.sha256,
              let packed = OldFixes.deflated(data), let text = try? (packed as NSData).decompressed(using: .zlib) as Data else { throw ServiceError.badResponse }
        let fixes = OldFixes.parse(text)
        guard !fixes.isEmpty else { throw ServiceError.badResponse }
        try text.write(to: file, options: .atomic)
        Storage.excludeFromBackup(file)
        return fixes
    }
}
