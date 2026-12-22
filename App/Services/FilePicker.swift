import UIKit
import UniformTypeIdentifiers

/// The system file picker, shown straight from UIKit. Files arrive as copies, so this also works when
/// the app was signed again with another bundle ID and has no entitlements for files of other apps.
@MainActor
final class FilePicker: NSObject, UIDocumentPickerDelegate {
    enum Failure: LocalizedError {
        case noWindow, notCopied(String)
        var errorDescription: String? {
            switch self {
            case .noWindow: L("file_no_window")
            case .notCopied(let name): L("file_not_copied", name)
            }
        }
    }
    typealias Completion = (Result<[URL], Error>) -> Void

    /// The picker holds its delegate weakly, so the delegate stays here until it has answered.
    private static var active: FilePicker?
    private let completion: Completion
    private let temporary: URL?

    private init(temporary: URL? = nil, completion: @escaping Completion) { self.temporary = temporary; self.completion = completion }

    /// Any file can be chosen. The caller checks what is inside. The result is empty when the user cancels.
    static func open(allowsMultiple: Bool = false, completion: @escaping Completion) {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        picker.allowsMultipleSelection = allowsMultiple
        present(picker, FilePicker(completion: completion))
    }

    static func export(_ data: Data, name: String, completion: @escaping Completion) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(name.replacingOccurrences(of: "/", with: "-"))
        try data.write(to: file)
        present(UIDocumentPickerViewController(forExporting: [file], asCopy: true), FilePicker(temporary: folder, completion: completion))
    }

    private static func present(_ picker: UIDocumentPickerViewController, _ delegate: FilePicker) {
        guard let top = topController else { return delegate.finish(.failure(Failure.noWindow)) }
        active = delegate
        picker.delegate = delegate
        top.present(picker, animated: true)
    }

    private static var topController: UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        var top = (scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first)?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }

    private func finish(_ result: Result<[URL], Error>) {
        if let temporary { try? FileManager.default.removeItem(at: temporary) }
        FilePicker.active = nil
        completion(result)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard temporary == nil else { return finish(.success(urls)) }
        do { finish(.success(try urls.map(AppFiles.takeOver))) } catch { finish(.failure(error)) }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish(.success([])) }
}

/// The app's own folder. It is also visible in the Files app and on a computer.
enum AppFiles {
    static let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]

    struct Item: Identifiable, Hashable {
        let url: URL
        let date: Date
        var id: URL { url }
        var name: String { url.lastPathComponent }
        var isFlightPlan: Bool { url.pathExtension.lowercased() == "fpl" }
    }

    /// Flight plans and aircraft files, newest first, also from subfolders.
    static func importable() -> [Item] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
        guard let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        return all.compactMap { $0 as? URL }.compactMap { url in
            guard ["fpl", "json"].contains(url.pathExtension.lowercased()), let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { return nil }
            return Item(url: url, date: v.contentModificationDate ?? .distantPast)
        }.sorted { $0.date > $1.date }
    }

    /// Moves the picker's temporary copy here. The same file picked twice is kept once.
    static func takeOver(_ file: URL) throws -> URL {
        let files = FileManager.default, name = file.deletingPathExtension().lastPathComponent, type = file.pathExtension
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        var target = folder.appendingPathComponent(file.lastPathComponent), number = 2
        while files.fileExists(atPath: target.path) {
            if files.contentsEqual(atPath: file.path, andPath: target.path) { return target }
            target = folder.appendingPathComponent("\(name) \(number)" + (type.isEmpty ? "" : "." + type))
            number += 1
        }
        do { try files.moveItem(at: file, to: target) } catch {
            do { try files.copyItem(at: file, to: target) } catch { throw FilePicker.Failure.notCopied(file.lastPathComponent) }
        }
        return target
    }
}
