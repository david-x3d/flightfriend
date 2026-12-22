import Foundation

/// World Magnetic Model 2025 (NOAA/NCEI and BGS, public domain), valid 2025.0 to 2030.0.
public enum MagneticModel {
    public static let validYears = 2025.0..<2030.0

    /// Magnetic declination in degrees, positive east. Outside the validity
    /// window the nearest valid date is used.
    public static func declination(at c: Coordinate, altitudeFt: Double = 0, date: Date = Date()) -> Double {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let year = calendar.component(.year, from: date)
        let start = calendar.date(from: DateComponents(year: year))!
        let end = calendar.date(from: DateComponents(year: year + 1))!
        return declination(at: c, altitudeFt: altitudeFt,
                           year: Double(year) + date.timeIntervalSince(start) / end.timeIntervalSince(start))
    }

    static func declination(at c: Coordinate, altitudeFt: Double, year: Double) -> Double {
        let dt = min(max(year, validYears.lowerBound), validYears.upperBound) - 2025
        let rad = Double.pi / 180
        let phi = min(max(c.latitude, -89.99), 89.99) * rad, lambda = c.longitude * rad, h = altitudeFt * 0.0003048
        // Geodetic to geocentric on the WGS84 ellipsoid (km).
        let a = 6378.137, e2 = 0.00669437999014
        let rc = a / (1 - e2 * sin(phi) * sin(phi)).squareRoot()
        let p = (rc + h) * cos(phi), z = (rc * (1 - e2) + h) * sin(phi)
        let r = (p * p + z * z).squareRoot(), phiC = asin(z / r)
        let ct = sin(phiC), st = cos(phiC), n = 12

        // Schmidt semi-normalized associated Legendre functions of colatitude and derivatives.
        var P = [[Double]](repeating: [Double](repeating: 0, count: n + 2), count: n + 2)
        var dP = P
        P[0][0] = 1
        for i in 1...n {
            for m in 0...i {
                if i == m {
                    let k = m == 1 ? 1 : (1 - 1 / (2 * Double(m))).squareRoot()
                    P[i][m] = k * st * P[i - 1][m - 1]
                    dP[i][m] = k * (st * dP[i - 1][m - 1] + ct * P[i - 1][m - 1])
                } else {
                    let di = Double(i), dm = Double(m), q = (di * di - dm * dm).squareRoot()
                    let k1 = (2 * di - 1) / q
                    let k2 = i > 1 ? ((di - 1) * (di - 1) - dm * dm).squareRoot() / q : 0
                    let prev = i > 1 ? P[i - 2][m] : 0, dPrev = i > 1 ? dP[i - 2][m] : 0
                    P[i][m] = k1 * ct * P[i - 1][m] - k2 * prev
                    dP[i][m] = k1 * (ct * dP[i - 1][m] - st * P[i - 1][m]) - k2 * dPrev
                }
            }
        }
        var x = 0.0, y = 0.0, zz = 0.0
        for row in coefficients {
            let i = Int(row[0]), m = Int(row[1])
            let g = row[2] + dt * row[4], hh = row[3] + dt * row[5]
            let ratio = pow(6371.2 / r, Double(i + 2))
            let cm = cos(Double(m) * lambda), sm = sin(Double(m) * lambda)
            x += ratio * (g * cm + hh * sm) * dP[i][m]
            y += ratio * Double(m) * (g * sm - hh * cm) * P[i][m] / st
            zz -= ratio * Double(i + 1) * (g * cm + hh * sm) * P[i][m]
        }
        let psi = phiC - phi
        let north = x * cos(psi) - zz * sin(psi)
        return atan2(y, north) / rad
    }

    // n, m, g, h, g-dot, h-dot
    private static let coefficients: [[Double]] = [
        [1, 0, -29351.8, 0.0, 12.0, 0.0],
        [1, 1, -1410.8, 4545.4, 9.7, -21.5],
        [2, 0, -2556.6, 0.0, -11.6, 0.0],
        [2, 1, 2951.1, -3133.6, -5.2, -27.7],
        [2, 2, 1649.3, -815.1, -8.0, -12.1],
        [3, 0, 1361.0, 0.0, -1.3, 0.0],
        [3, 1, -2404.1, -56.6, -4.2, 4.0],
        [3, 2, 1243.8, 237.5, 0.4, -0.3],
        [3, 3, 453.6, -549.5, -15.6, -4.1],
        [4, 0, 895.0, 0.0, -1.6, 0.0],
        [4, 1, 799.5, 278.6, -2.4, -1.1],
        [4, 2, 55.7, -133.9, -6.0, 4.1],
        [4, 3, -281.1, 212.0, 5.6, 1.6],
        [4, 4, 12.1, -375.6, -7.0, -4.4],
        [5, 0, -233.2, 0.0, 0.6, 0.0],
        [5, 1, 368.9, 45.4, 1.4, -0.5],
        [5, 2, 187.2, 220.2, 0.0, 2.2],
        [5, 3, -138.7, -122.9, 0.6, 0.4],
        [5, 4, -142.0, 43.0, 2.2, 1.7],
        [5, 5, 20.9, 106.1, 0.9, 1.9],
        [6, 0, 64.4, 0.0, -0.2, 0.0],
        [6, 1, 63.8, -18.4, -0.4, 0.3],
        [6, 2, 76.9, 16.8, 0.9, -1.6],
        [6, 3, -115.7, 48.8, 1.2, -0.4],
        [6, 4, -40.9, -59.8, -0.9, 0.9],
        [6, 5, 14.9, 10.9, 0.3, 0.7],
        [6, 6, -60.7, 72.7, 0.9, 0.9],
        [7, 0, 79.5, 0.0, -0.0, 0.0],
        [7, 1, -77.0, -48.9, -0.1, 0.6],
        [7, 2, -8.8, -14.4, -0.1, 0.5],
        [7, 3, 59.3, -1.0, 0.5, -0.8],
        [7, 4, 15.8, 23.4, -0.1, 0.0],
        [7, 5, 2.5, -7.4, -0.8, -1.0],
        [7, 6, -11.1, -25.1, -0.8, 0.6],
        [7, 7, 14.2, -2.3, 0.8, -0.2],
        [8, 0, 23.2, 0.0, -0.1, 0.0],
        [8, 1, 10.8, 7.1, 0.2, -0.2],
        [8, 2, -17.5, -12.6, 0.0, 0.5],
        [8, 3, 2.0, 11.4, 0.5, -0.4],
        [8, 4, -21.7, -9.7, -0.1, 0.4],
        [8, 5, 16.9, 12.7, 0.3, -0.5],
        [8, 6, 15.0, 0.7, 0.2, -0.6],
        [8, 7, -16.8, -5.2, -0.0, 0.3],
        [8, 8, 0.9, 3.9, 0.2, 0.2],
        [9, 0, 4.6, 0.0, -0.0, 0.0],
        [9, 1, 7.8, -24.8, -0.1, -0.3],
        [9, 2, 3.0, 12.2, 0.1, 0.3],
        [9, 3, -0.2, 8.3, 0.3, -0.3],
        [9, 4, -2.5, -3.3, -0.3, 0.3],
        [9, 5, -13.1, -5.2, 0.0, 0.2],
        [9, 6, 2.4, 7.2, 0.3, -0.1],
        [9, 7, 8.6, -0.6, -0.1, -0.2],
        [9, 8, -8.7, 0.8, 0.1, 0.4],
        [9, 9, -12.9, 10.0, -0.1, 0.1],
        [10, 0, -1.3, 0.0, 0.1, 0.0],
        [10, 1, -6.4, 3.3, 0.0, 0.0],
        [10, 2, 0.2, 0.0, 0.1, -0.0],
        [10, 3, 2.0, 2.4, 0.1, -0.2],
        [10, 4, -1.0, 5.3, -0.0, 0.1],
        [10, 5, -0.6, -9.1, -0.3, -0.1],
        [10, 6, -0.9, 0.4, 0.0, 0.1],
        [10, 7, 1.5, -4.2, -0.1, 0.0],
        [10, 8, 0.9, -3.8, -0.1, -0.1],
        [10, 9, -2.7, 0.9, -0.0, 0.2],
        [10, 10, -3.9, -9.1, -0.0, -0.0],
        [11, 0, 2.9, 0.0, 0.0, 0.0],
        [11, 1, -1.5, 0.0, -0.0, -0.0],
        [11, 2, -2.5, 2.9, 0.0, 0.1],
        [11, 3, 2.4, -0.6, 0.0, -0.0],
        [11, 4, -0.6, 0.2, 0.0, 0.1],
        [11, 5, -0.1, 0.5, -0.1, -0.0],
        [11, 6, -0.6, -0.3, 0.0, -0.0],
        [11, 7, -0.1, -1.2, -0.0, 0.1],
        [11, 8, 1.1, -1.7, -0.1, -0.0],
        [11, 9, -1.0, -2.9, -0.1, 0.0],
        [11, 10, -0.2, -1.8, -0.1, 0.0],
        [11, 11, 2.6, -2.3, -0.1, 0.0],
        [12, 0, -2.0, 0.0, 0.0, 0.0],
        [12, 1, -0.2, -1.3, 0.0, -0.0],
        [12, 2, 0.3, 0.7, -0.0, 0.0],
        [12, 3, 1.2, 1.0, -0.0, -0.1],
        [12, 4, -1.3, -1.4, -0.0, 0.1],
        [12, 5, 0.6, -0.0, -0.0, -0.0],
        [12, 6, 0.6, 0.6, 0.1, -0.0],
        [12, 7, 0.5, -0.1, -0.0, -0.0],
        [12, 8, -0.1, 0.8, 0.0, 0.0],
        [12, 9, -0.4, 0.1, 0.0, -0.0],
        [12, 10, -0.2, -1.0, -0.1, -0.0],
        [12, 11, -1.3, 0.1, -0.0, 0.0],
        [12, 12, -0.7, 0.2, -0.1, -0.1]
    ]
}
