import Foundation

/// Procedural, fictional terrain used only by the phase 1 mockup.
/// World coordinates are nautical miles: x = east, y = north. Heights are feet.
enum SampleTerrain {
    struct Bitmap {
        let width: Int
        let height: Int
        var rgba: [UInt8]
    }

    private static func hash(_ x: Int32, _ y: Int32) -> Float {
        var h = UInt32(bitPattern: x) &* 374_761_393 &+ UInt32(bitPattern: y) &* 668_265_263
        h = (h ^ (h >> 13)) &* 1_274_126_177
        h ^= h >> 16
        return Float(h & 0xFFFF) / 65535
    }

    private static func noise(_ x: Float, _ y: Float) -> Float {
        let fx = x.rounded(.down), fy = y.rounded(.down)
        let ix = Int32(fx), iy = Int32(fy)
        let tx = x - fx, ty = y - fy
        let ux = tx * tx * tx * (tx * (tx * 6 - 15) + 10)
        let uy = ty * ty * ty * (ty * (ty * 6 - 15) + 10)
        let a = hash(ix, iy), b = hash(ix + 1, iy)
        let c = hash(ix, iy + 1), d = hash(ix + 1, iy + 1)
        return (a + (b - a) * ux) + ((c + (d - c) * ux) - (a + (b - a) * ux)) * uy
    }

    private static func fbm(_ x: Float, _ y: Float, octaves: Int, ridged: Bool) -> Float {
        var sum: Float = 0, amp: Float = 0.5, px = x, py = y
        for _ in 0..<octaves {
            let n = noise(px, py)
            sum += amp * (ridged ? 1 - abs(2 * n - 1) : n)
            amp *= 0.5
            let rx = px * 1.6 - py * 1.2 + 17.3
            py = px * 1.2 + py * 1.6 + 5.1
            px = rx
        }
        return sum
    }

    /// Distance from a point to a segment, used to place the mountain ridge.
    private static func segment(_ x: Float, _ y: Float, _ ax: Float, _ ay: Float,
                                _ bx: Float, _ by: Float) -> Float {
        let dx = bx - ax, dy = by - ay
        let t = max(0, min(1, ((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)))
        let ex = x - ax - t * dx, ey = y - ay - t * dy
        return (ex * ex + ey * ey).squareRoot()
    }

    static func isWater(_ x: Float, _ y: Float) -> Bool {
        let wobble = fbm(x * 0.22, y * 0.22, octaves: 3, ridged: false) * 1.1
        func lake(_ cx: Float, _ cy: Float, _ rx: Float, _ ry: Float, _ tilt: Float) -> Bool {
            let dx = x - cx, dy = y - cy
            let u = (dx * cos(tilt) + dy * sin(tilt)) / rx
            let v = (-dx * sin(tilt) + dy * cos(tilt)) / ry
            return u * u + v * v < 0.35 + wobble
        }
        return lake(66, -52, 11, 4.5, 0.5) || lake(8, -30, 4, 2.2, -0.6) || lake(24, 12, 5, 2, 0.2)
    }

    static func height(_ x: Float, _ y: Float) -> Float {
        let valleys = fbm(x * 0.13 + 31, y * 0.13, octaves: 6, ridged: true)
        let rolling = 350 + 1100 * fbm(x * 0.07, y * 0.07, octaves: 3, ridged: false)
            + 1100 * valleys * valleys
        let d1 = segment(x, y, 37, -16, 80, -29)
        let d2 = segment(x, y, -30, -48, 14, -66)
        let mass = exp(-d1 * d1 / 22) + 0.85 * exp(-d2 * d2 / 110)
        let peaks = fbm(x * 0.17 + 9, y * 0.17, octaves: 6, ridged: true)
        return rolling + mass * (800 + 5600 * peaks * peaks)
    }

    private static func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> {
        a + (b - a) * max(0, min(1, t))
    }

    private static func tint(_ h: Float) -> SIMD3<Float> {
        let stops: [(Float, SIMD3<Float>)] = [
            (600, [0.15, 0.24, 0.20]), (1400, [0.21, 0.29, 0.22]), (2300, [0.33, 0.33, 0.24]),
            (3300, [0.42, 0.37, 0.29]), (4800, [0.58, 0.55, 0.50]),
        ]
        for i in 1..<stops.count where h < stops[i].0 {
            return mix(stops[i - 1].1, stops[i].1, (h - stops[i - 1].0) / (stops[i].0 - stops[i - 1].0))
        }
        return stops[stops.count - 1].1
    }

    /// Woodland patches break up the lowlands so ground movement stays visible.
    private static func ground(_ x: Float, _ y: Float, _ h: Float) -> SIMD3<Float> {
        let woods = fbm(x * 0.55 + 3, y * 0.55, octaves: 4, ridged: false)
        let cover = max(0, min(1, (woods - 0.47) * 14)) * max(0, min(1, (3000 - h) / 900))
        return mix(tint(h), [0.10, 0.20, 0.17], cover * 0.62)
    }

    private static func shade(_ x: Float, _ y: Float, _ h: Float, step: Float) -> Float {
        let k = 1 / (step * 6076)
        let gx = (height(x + step, y) - h) * k
        let gy = (height(x, y + step) - h) * k
        // Light from the north-west, vertically exaggerated for legibility.
        return max(0.45, min(1.6, 1 + (gx - gy) * 3.2))
    }

    private static func put(_ c: SIMD3<Float>, _ out: inout [UInt8], _ i: Int) {
        out[i] = UInt8(max(0, min(1, c.x)) * 255)
        out[i + 1] = UInt8(max(0, min(1, c.y)) * 255)
        out[i + 2] = UInt8(max(0, min(1, c.z)) * 255)
        out[i + 3] = 255
    }

    /// Top-down chart relief. Row 0 is the northern edge.
    static func relief(west: Float, north: Float, span: Float, pixels: Int) -> Bitmap {
        var rgba = [UInt8](repeating: 255, count: pixels * pixels * 4)
        let step = span / Float(pixels)
        for row in 0..<pixels {
            for col in 0..<pixels {
                let x = west + Float(col) * step, y = north - Float(row) * step
                let c: SIMD3<Float>
                if isWater(x, y) {
                    c = [0.08, 0.20, 0.30]
                } else {
                    let h = height(x, y)
                    c = ground(x, y, h) * shade(x, y, h, step: 0.15) * 0.82
                }
                put(c, &rgba, (row * pixels + col) * 4)
            }
        }
        return Bitmap(width: pixels, height: pixels, rgba: rgba)
    }

    /// Terrain is colored only within this distance (NM), roughly three minutes ahead.
    static let warningRange: Float = 6.5

    /// Forward view, marched column by column from near to far. Roll is applied by the view.
    static func perspective(x: Float, y: Float, altitude: Float, track: Float, pitch: Float,
                            fieldOfView: Float, width: Int, height rows: Int) -> Bitmap {
        var rgba = [UInt8](repeating: 255, count: width * rows * 4)
        let rad = Float.pi / 180
        let focal = Float(width) / 2 / tan(fieldOfView / 2 * rad)
        let horizon = Float(rows) / 2 + focal * tan(pitch * rad)
        let zenith: SIMD3<Float> = [0.05, 0.16, 0.34], haze: SIMD3<Float> = [0.50, 0.63, 0.72]

        for row in 0..<rows {
            let c = mix(haze, zenith, (horizon - Float(row)) / (Float(rows) * 0.5))
            for col in 0..<width { put(c, &rgba, (row * width + col) * 4) }
        }
        for col in 0..<width {
            let lateral = (Float(col) - Float(width) / 2) / focal
            let s = sin(track * rad), k = cos(track * rad)
            let dirX = s + k * lateral, dirY = k - s * lateral
            var filled = rows
            var dist: Float = 0.25
            while dist < 60 && filled > 0 {
                let wx = x + dirX * dist, wy = y + dirY * dist
                let ground = height(wx, wy)
                let top = max(0, Int(horizon + focal * (altitude - ground) / (dist * 6076)))
                if top < filled {
                    var c: SIMD3<Float>
                    if isWater(wx, wy) {
                        c = [0.11, 0.30, 0.46]
                    } else {
                        c = self.ground(wx, wy, ground) * shade(wx, wy, ground, step: 0.06) * 1.25
                        // One-mile grid as a motion and scale cue, faded before it aliases.
                        let gx = abs(wx - wx.rounded()), gy = abs(wy - wy.rounded())
                        let line = 0.010 + dist * 0.0016
                        let ink = max(0, 1 - min(gx, gy) / line) * max(0, 1 - dist / 12)
                        c = mix(c, [0.80, 0.88, 0.90], 0.42 * ink)
                        if dist < warningRange, ground > altitude - 100 {
                            c = mix(c, [0.93, 0.16, 0.14], 0.74)
                        } else if dist < warningRange, ground > altitude - 1000 {
                            c = mix(c, [1.0, 0.70, 0.10], 0.62)
                        }
                    }
                    c = mix(c, haze, 1 - exp(-dist * dist / 1500))
                    for row in top..<filled { put(c, &rgba, (row * width + col) * 4) }
                    filled = top
                }
                dist *= 1.0045
                dist += 0.002
            }
        }
        return Bitmap(width: width, height: rows, rgba: rgba)
    }
}
