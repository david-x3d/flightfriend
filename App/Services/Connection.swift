import Foundation
import Network

/// Whether the device has any network. True until the system reports otherwise.
final class Connection: @unchecked Sendable {
    static let shared = Connection()
    private let monitor = NWPathMonitor()
    private let lock = NSLock()
    private var online = true

    var isOnline: Bool { lock.withLock { online } }

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            lock.withLock { self.online = path.status != .unsatisfied }
        }
        monitor.start(queue: DispatchQueue(label: "flightfriend.connection"))
    }
}
