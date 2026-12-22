import Foundation

/// Small JSON files in Application Support.
enum Storage {
    static let root: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return directory(base.appendingPathComponent(isDemo ? "flightfriend-demo" : "flightfriend"))
    }()
    /// Demo runs keep everything in their own place, so they never touch the user's aircraft and plans.
    static let isDemo = ProcessInfo.processInfo.arguments.contains("-demo")
    static let defaults = isDemo ? UserDefaults(suiteName: "demo") ?? .standard : .standard

    static func directory(_ url: URL) -> URL {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func folder(_ name: String) -> URL { directory(root.appendingPathComponent(name)) }

    static func load<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        let file = root.appendingPathComponent(name)
        guard let data = try? Data(contentsOf: file) else { return nil }
        do { return try JSONDecoder().decode(type, from: data) } catch {
            // The next save would replace what this version cannot read, so a copy stays.
            try? FileManager.default.copyItem(at: file, to: file.appendingPathExtension("unreadable"))
            return nil
        }
    }

    static func save<T: Encodable>(_ value: T, _ name: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: root.appendingPathComponent(name), options: .atomic)
    }

    static func delete(_ name: String) { try? FileManager.default.removeItem(at: root.appendingPathComponent(name)) }

    /// Downloads can be fetched again, so they stay out of device backups.
    static func excludeFromBackup(_ url: URL) {
        var url = url, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }
}

enum Keychain {
    enum Item: String { case openAIP, autorouterUser, autorouterPassword }

    private static func query(_ item: Item) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "flightfriend", kSecAttrAccount: item.rawValue]
    }

    static func read(_ item: Item) -> String {
        var q = query(item)
        q[kSecReturnData] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static func write(_ value: String, _ item: Item) {
        SecItemDelete(query(item) as CFDictionary)
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var q = query(item)
        q[kSecValueData] = Data(trimmed.utf8)
        q[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(q as CFDictionary, nil)
    }
}
