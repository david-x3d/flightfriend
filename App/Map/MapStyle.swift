import FlightCore
import Foundation

enum MapStyle {
    /// Hosted style used only to define which files an offline pack contains.
    static let packStyle = URL(string: "https://tiles.openfreemap.org/styles/dark")!
    private static let tileJSON = URL(string: "https://tiles.openfreemap.org/planet")!

    /// OpenFreeMap puts a build date in its tile URLs, so the current one must be looked up.
    static func fetchTemplate() async -> String? {
        struct Reply: Decodable { let tiles: [String] }
        var request = URLRequest(url: tileJSON, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return (try? JSONDecoder().decode(Reply.self, from: data))?.tiles.first
    }

    /// Writes the style with real file paths and returns its URL.
    static func write(template: String?) -> URL? {
        guard var text = try? String(contentsOf: WorldData.folder.appendingPathComponent("style.json"), encoding: .utf8) else { return nil }
        text = text.replacingOccurrences(of: "__WORLD__", with: WorldData.folder.absoluteString)
            .replacingOccurrences(of: "__TILES__", with: template ?? "https://tiles.openfreemap.org/planet/{z}/{x}/{y}.pbf")
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("style-\(abs((template ?? "").hashValue)).json")
        try? text.write(to: file, atomically: true, encoding: .utf8)
        return file
    }
}
