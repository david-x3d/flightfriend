import Foundation

/// Worldwide IFR waypoints from FlightGear. They are from 2013 and under the GPL, so they are not part
/// of the app: it downloads them once when the user asks for them.
public enum OldFixes {
    /// Shown wherever a point from this file appears. It also stays with points in saved plans.
    public static let label = "FlightGear 2013"
    /// A fixed version of the file, so that it can be compared with the checksum.
    public static let url = URL(string: "https://gitlab.com/flightgear/fgdata/-/raw/f9079b12b9643366ccbd2d177f8532ed27b582db/Navaids/fix.dat.gz")!
    public static let sha256 = "0be045e8acdcb2cf0656084063d58768976da4cd02902542e1bdb1fe44c23b95"

    /// Some points moved by more than 100 NM since then. Within this distance a newer point of the same name wins.
    static let radiusNM = 300.0

    /// Reads "latitude longitude name" lines. The file has Windows line ends, and without removing them no name would
    /// ever match. Only names of five letters count: others look like airways ("UL607") or exist many times ("N").
    public static func parse(_ file: Data) -> [Waypoint] {
        var out: [Waypoint] = []
        out.reserveCapacity(100_000)
        for line in file.split(whereSeparator: { $0 == 10 || $0 == 13 }) {
            let f = line.split(separator: 32)
            guard f.count == 3, f[2].count == 5, f[2].allSatisfy({ (65...90).contains($0 & 0xDF) && $0 < 128 }),
                  let lat = Double(String(decoding: f[0], as: UTF8.self)), let lon = Double(String(decoding: f[1], as: UTF8.self)) else { continue }
            let c = Coordinate(lat, lon)
            guard c.isValid else { continue }
            out.append(Waypoint(kind: .fix, ident: String(decoding: f[2], as: UTF8.self).uppercased(), name: label, coordinate: c))
        }
        return out
    }

    /// The compressed part of a gzip file, without its header and checksum.
    public static func deflated(_ gzip: Data) -> Data? {
        let b = [UInt8](gzip)
        guard b.count > 18, b[0] == 0x1F, b[1] == 0x8B, b[2] == 8 else { return nil }
        let flags = b[3], end = b.count - 8
        var at = 10
        if flags & 4 != 0 { at += 2 + Int(b[10]) + Int(b[11]) << 8 }
        for flag: UInt8 in [8, 16] where flags & flag != 0 { // File name and comment end with a zero.
            while at < end, b[at] != 0 { at += 1 }
            at += 1
        }
        if flags & 2 != 0 { at += 2 }
        return at < end ? Data(b[at..<end]) : nil
    }
}
