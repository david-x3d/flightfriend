import Foundation

/// GDL 90 is the protocol portable ADS-B receivers such as Stratux send over Wi-Fi.
/// Field layout follows the messages Stratux builds (main/gen_gdl90.go, main/traffic.go).
public enum GDL90 {
    public static let port: UInt16 = 4000

    public struct Target: Hashable, Sendable {
        /// 24-bit address together with its type, because self-assigned codes can repeat ICAO ones.
        public var address: UInt32
        public var addressType: UInt8
        public var isAlerted: Bool
        public var coordinate: Coordinate
        /// Pressure altitude, referenced to 1013.25 hPa.
        public var pressureAltitudeFt: Double?
        public var isAirborne: Bool
        public var isExtrapolated: Bool
        /// Nil when the sender has no valid track.
        public var track: Double?
        public var groundSpeed: Double?
        public var verticalSpeed: Double?
        public var nic: UInt8, nacp: UInt8
        public var category: UInt8
        public var callsign: String

        public init(address: UInt32, addressType: UInt8 = 0, isAlerted: Bool = false, coordinate: Coordinate, pressureAltitudeFt: Double?, isAirborne: Bool = true,
                    isExtrapolated: Bool = false, track: Double?, groundSpeed: Double?, verticalSpeed: Double? = nil, nic: UInt8 = 8, nacp: UInt8 = 9, category: UInt8 = 1, callsign: String = "") {
            self.address = address; self.addressType = addressType; self.isAlerted = isAlerted; self.coordinate = coordinate
            self.pressureAltitudeFt = pressureAltitudeFt; self.isAirborne = isAirborne; self.isExtrapolated = isExtrapolated
            self.track = track; self.groundSpeed = groundSpeed; self.verticalSpeed = verticalSpeed
            self.nic = nic; self.nacp = nacp; self.category = category; self.callsign = callsign
        }

        /// A receiver without a position sends zeros.
        public var hasPosition: Bool { coordinate.isValid && !(coordinate.latitude == 0 && coordinate.longitude == 0) }

        /// 95 percent horizontal accuracy in metres for the reported category.
        public var accuracyM: Double? {
            switch nacp {
            case 11: 3
            case 10: 10
            case 9: 30
            case 8: 92.6
            case 7: 185.2
            case 6: 555.6
            case 5: 926
            case 4: 1852
            default: nil
            }
        }
    }

    public enum Message: Hashable, Sendable {
        case heartbeat(gpsValid: Bool)
        case ownship(Target)
        /// `accuracyM` is nil when the receiver does not state it.
        case ownshipAltitude(feet: Double, accuracyM: Double?)
        case traffic(Target)
        case device(name: String, altitudeIsMSL: Bool)
        case attitude(Attitude)
    }

    // MARK: Framing

    private static let table: [UInt16] = (0..<256).map { i in
        (0..<8).reduce(UInt16(i) << 8) { crc, _ in (crc << 1) ^ (crc & 0x8000 != 0 ? 0x1021 : 0) }
    }

    static func checksum<S: Sequence>(_ bytes: S) -> UInt16 where S.Element == UInt8 {
        bytes.reduce(0) { table[Int($0 >> 8)] ^ ($0 << 8) ^ UInt16($1) }
    }

    /// Splits a datagram into frames, undoes escaping and drops frames with a wrong checksum.
    static func frames(_ data: Data) -> [[UInt8]] {
        data.split(separator: 0x7E).compactMap { part in
            var out: [UInt8] = [], escaped = false
            for b in part {
                if escaped { out.append(b ^ 0x20); escaped = false } else if b == 0x7D { escaped = true } else { out.append(b) }
            }
            guard !escaped, out.count >= 3 else { return nil }
            let sum = UInt16(out[out.count - 2]) | UInt16(out[out.count - 1]) << 8
            out.removeLast(2)
            return checksum(out) == sum ? out : nil
        }
    }

    public static func frame(_ message: [UInt8]) -> Data {
        let sum = checksum(message)
        var out: [UInt8] = [0x7E]
        for b in message + [UInt8(sum & 0xFF), UInt8(sum >> 8)] {
            if b == 0x7E || b == 0x7D { out += [0x7D, b ^ 0x20] } else { out.append(b) }
        }
        return Data(out + [0x7E])
    }

    // MARK: Decoding

    public static func decode(_ data: Data) -> [Message] { frames(data).compactMap(message) }

    private static func signed16(_ m: [UInt8], _ i: Int) -> Int16 { Int16(bitPattern: UInt16(m[i]) << 8 | UInt16(m[i + 1])) }

    private static func message(_ m: [UInt8]) -> Message? {
        switch m[0] {
        case 0x00 where m.count >= 7: return .heartbeat(gpsValid: m[1] & 0x80 != 0)
        case 0x0A where m.count >= 28: return .ownship(target(m))
        case 0x14 where m.count >= 28: return .traffic(target(m))
        case 0x0B where m.count >= 5:
            let merit = (UInt16(m[3]) << 8 | UInt16(m[4])) & 0x7FFF
            return .ownshipAltitude(feet: Double(signed16(m, 1)) * 5, accuracyM: merit >= 0x7EEE ? nil : Double(merit))
        case 0x65 where m.count >= 39 && m[1] == 0:
            let name = String(decoding: m[11..<19].prefix { $0 != 0 }, as: UTF8.self).trimmingCharacters(in: .whitespaces)
            return .device(name: name, altitudeIsMSL: m[38] & 1 != 0)
        case 0x65 where m.count >= 12 && m[1] == 1:
            let roll = signed16(m, 2), pitch = signed16(m, 4)
            guard abs(Int(roll)) <= 1800, abs(Int(pitch)) <= 900 else { return nil } // 0x7FFF means invalid
            return .attitude(Attitude(pitch: Double(pitch) / 10, bank: Double(roll) / 10))
        default: return nil
        }
    }

    private static func target(_ m: [UInt8]) -> Target {
        func angle(_ i: Int) -> Double {
            let raw = Int32(bitPattern: UInt32(m[i]) << 24 | UInt32(m[i + 1]) << 16 | UInt32(m[i + 2]) << 8) >> 8
            return Double(raw) * 180 / 8_388_608
        }
        let altitude = Int(m[11]) << 4 | Int(m[12]) >> 4, speed = Int(m[14]) << 4 | Int(m[15]) >> 4
        let climb = Int(Int16(bitPattern: (UInt16(m[15] & 0x0F) << 8 | UInt16(m[16])) << 4) >> 4)
        let name = String(decoding: m[19..<27].map { (0x21...0x7E).contains($0) ? $0 : 0x20 }, as: UTF8.self)
        return Target(address: UInt32(m[2]) << 16 | UInt32(m[3]) << 8 | UInt32(m[4]), addressType: m[1] & 0x0F, isAlerted: m[1] >> 4 == 1,
                      coordinate: Coordinate(angle(5), angle(8)), pressureAltitudeFt: altitude == 0xFFF ? nil : Double(altitude) * 25 - 1000,
                      isAirborne: m[12] & 0x08 != 0, isExtrapolated: m[12] & 0x04 != 0,
                      track: m[12] & 0x03 == 1 ? Double(m[17]) * 360 / 256 : nil, groundSpeed: speed == 0xFFF ? nil : Double(speed),
                      verticalSpeed: climb == -2048 ? nil : Double(climb) * 64, nic: m[13] >> 4, nacp: m[13] & 0x0F, category: m[18],
                      callsign: name.trimmingCharacters(in: .whitespaces))
    }

    // MARK: Encoding, used to test the whole path from the network to the map

    public static func encode(_ message: Message) -> Data {
        func pair(_ v: Int) -> [UInt8] { [UInt8(truncatingIfNeeded: v >> 8), UInt8(truncatingIfNeeded: v)] }
        switch message {
        case .heartbeat(let valid): return frame([0x00, valid ? 0x81 : 0x01, 0x01, 0, 0, 0, 0])
        case .ownship(let t): return frame(bytes(0x0A, t))
        case .traffic(let t): return frame(bytes(0x14, t))
        case .ownshipAltitude(let feet, let accuracy): return frame([0x0B] + pair(Int(feet / 5)) + pair(accuracy.map { Int($0) } ?? 0x7FFF))
        case .device(let name, let msl):
            let short = Array(name.utf8.prefix(8))
            return frame([0x65, 0, 1] + [UInt8](repeating: 0xFF, count: 8) + short + [UInt8](repeating: 0, count: 24 - short.count + 3) + [msl ? 1 : 0])
        case .attitude(let a): return frame([0x65, 1] + pair(Int((a.bank * 10).rounded())) + pair(Int((a.pitch * 10).rounded())) + [UInt8](repeating: 0xFF, count: 6))
        }
    }

    private static func bytes(_ id: UInt8, _ t: Target) -> [UInt8] {
        func angle(_ v: Double) -> [UInt8] {
            let raw = Int((v * 8_388_608 / 180).rounded())
            return [16, 8, 0].map { UInt8(truncatingIfNeeded: raw >> $0) }
        }
        let altitude = t.pressureAltitudeFt.map { Int((($0 + 1000) / 25).rounded()) } ?? 0xFFF, speed = t.groundSpeed.map { Int($0.rounded()) } ?? 0xFFF
        let climb = t.verticalSpeed.map { Int(($0 / 64).rounded()) } ?? -2048
        let flags: UInt8 = (t.isAirborne ? 8 : 0) | (t.isExtrapolated ? 4 : 0) | (t.track == nil ? 0 : 1)
        var out: [UInt8] = [id, (t.isAlerted ? 0x10 : 0) | t.addressType, UInt8(truncatingIfNeeded: t.address >> 16), UInt8(truncatingIfNeeded: t.address >> 8), UInt8(truncatingIfNeeded: t.address)]
        out += angle(t.coordinate.latitude) + angle(t.coordinate.longitude)
        out += [UInt8(truncatingIfNeeded: altitude >> 4), UInt8(truncatingIfNeeded: altitude << 4) | flags, t.nic << 4 | t.nacp]
        out += [UInt8(truncatingIfNeeded: speed >> 4), UInt8(truncatingIfNeeded: speed << 4) | UInt8(truncatingIfNeeded: climb >> 8) & 0x0F, UInt8(truncatingIfNeeded: climb)]
        out += [UInt8(truncatingIfNeeded: Int(((t.track ?? 0) * 256 / 360).rounded())), t.category]
        let name = Array(t.callsign.utf8.prefix(8))
        return out + name + [UInt8](repeating: 0x20, count: 8 - name.count) + [0]
    }
}
