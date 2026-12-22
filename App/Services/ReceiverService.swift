import FlightCore
import Foundation
import Observation

/// Listens for a portable ADS-B receiver on the same Wi-Fi. Nothing is sent.
@MainActor @Observable
final class ReceiverService {
    private(set) var isOn = false
    private(set) var failed = false
    /// Name the receiver gives itself, for example "Stratux".
    private(set) var name: String?
    private(set) var lastMessage: Date?
    private(set) var gpsValid = false
    private(set) var picture = TrafficPicture()
    private(set) var pressureAltitude: (feet: Double, time: Date)?

    @ObservationIgnored var onFix: ((Fix) -> Void)?
    @ObservationIgnored private var attitudeSample: (value: Attitude, time: Date)?
    @ObservationIgnored private var altitude: (feet: Double, accuracyM: Double?, time: Date)?
    @ObservationIgnored private var altitudeIsMSL = false
    @ObservationIgnored private var source: DispatchSourceRead?
    @ObservationIgnored private let queue = DispatchQueue(label: "receiver")

    func isConnected(_ now: Date) -> Bool { lastMessage.map { now.timeIntervalSince($0) < 5 } ?? false }

    /// Nil when the last sample is too old to fly by.
    func attitude(_ now: Date) -> Attitude? { attitudeSample.flatMap { now.timeIntervalSince($0.time) < 1 ? $0.value : nil } }

    func pressureAltitude(_ now: Date) -> Double? { pressureAltitude.flatMap { now.timeIntervalSince($0.time) < 5 ? $0.feet : nil } }

    func traffic(around own: Coordinate?, ownAddress: UInt32?, now: Date) -> [Traffic] {
        var copy = picture
        return copy.traffic(around: own, pressureAltitudeFt: pressureAltitude(now), ownAddress: ownAddress, now: now)
    }

    func set(_ on: Bool) { on ? start() : stop() }

    private func start() {
        guard source == nil else { return }
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        var yes: Int32 = 1
        // The old socket closes a moment after a restart.
        setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &yes, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = GDL90.port.bigEndian
        address.sin_addr.s_addr = INADDR_ANY
        let bound = withUnsafePointer(to: &address) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        isOn = true
        guard fd >= 0, bound == 0, fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else {
            if fd >= 0 { close(fd) }
            failed = true
            return
        }
        failed = false
        source = Self.listen(fd, on: queue) { [weak self] messages in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.handle(messages) } }
        }
    }

    /// Runs on the background queue, so it must not belong to the main actor.
    nonisolated private static func listen(_ fd: Int32, on queue: DispatchQueue, receive: @escaping @Sendable ([GDL90.Message]) -> Void) -> DispatchSourceRead {
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler {
            var buffer = [UInt8](repeating: 0, count: 65_536), messages: [GDL90.Message] = []
            while true {
                let n = recv(fd, &buffer, buffer.count, 0)
                guard n > 0 else { break }
                messages += GDL90.decode(Data(buffer[0..<n]))
            }
            if !messages.isEmpty { receive(messages) }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        return source
    }

    private func stop() {
        source?.cancel()
        source = nil
        isOn = false
        failed = false
        name = nil
        lastMessage = nil
        gpsValid = false
        attitudeSample = nil
        altitude = nil
        pressureAltitude = nil
        picture.removeAll()
    }

    /// iOS can take the socket away while the app is suspended.
    func restart() {
        guard isOn else { return }
        source?.cancel()
        source = nil
        start()
    }

    private func handle(_ messages: [GDL90.Message]) {
        guard isOn else { return }
        let now = Date()
        lastMessage = now
        for m in messages {
            switch m {
            case .heartbeat(let valid): gpsValid = valid
            case .device(let n, let msl):
                if name != n { name = n }
                altitudeIsMSL = msl
            case .attitude(let a): attitudeSample = (a, now)
            case .ownshipAltitude(let feet, let accuracy): altitude = (feet, accuracy, now)
            case .traffic(let t): picture.update(t, at: now)
            case .ownship(let t):
                pressureAltitude = t.pressureAltitudeFt.map { ($0, now) }
                // Without a stated reference the altitude may be above the ellipsoid, up to 160 ft off in Europe.
                guard t.hasPosition, let accuracy = t.accuracyM, altitudeIsMSL, let altitude, now.timeIntervalSince(altitude.time) < 3 else { continue }
                onFix?(Fix(time: now, coordinate: t.coordinate, altitudeFt: altitude.feet, groundSpeed: t.groundSpeed,
                           track: (t.groundSpeed ?? 0) > 3 ? t.track : nil, horizontalAccuracyM: accuracy, verticalAccuracyM: altitude.accuracyM ?? -1))
            }
        }
    }
}
