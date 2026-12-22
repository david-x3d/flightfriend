import Foundation

/// Waypoints between Cologne and the Canary Islands with positions supplied by the pilot. They are
/// always available offline and win over any other data set for the same name in the same area.
public enum RoutePoints {
    public static let all: [Waypoint] = table.split(separator: "\n").compactMap { line in
        let f = line.split(separator: " ")
        guard f.count == 4, let latitude = Double(f[1]), let longitude = Double(f[2]) else { return nil }
        return Waypoint(kind: f[3] == "VOR" ? .navaid : .fix, ident: String(f[0]), name: String(f[3]), coordinate: Coordinate(latitude, longitude))
    }

    /// Another point with the same name counts as the same one within this distance.
    static let radiusNM = 30.0

    private static let table = """
    NVO 50.822700 6.636540 VOR
    MAPAD 50.829500 6.019070 FIX
    NAVAK 50.826944 5.921944 FIX
    SOGRI 50.806400 5.045280 FIX
    KENAP 49.958610 4.093890 FIX
    DIDOR 49.313610 3.281940 FIX
    LMG 45.815917 1.025583 VOR
    PPN 42.733700 -1.702000 VOR
    VASUM 42.271900 -2.011000 FIX
    BAN 41.324000 -2.630000 VOR
    BOSIO 40.340900 -3.520580 FIX
    KAMPO 39.733300 -4.055390 FIX
    MOLIN 39.000000 -4.685750 FIX
    HIJ 38.508100 -5.099690 VOR
    SVL 37.428000 -5.762000 VOR
    CLANA 36.509000 -6.727000 FIX
    KORNO 35.833300 -7.416670 FIX
    ABODA 35.413900 -7.833330 FIX
    IBALU 34.444400 -8.789170 FIX
    ERMED 33.015300 -10.136400 FIX
    TOVRA 31.753900 -11.277500 FIX
    VEDOD 30.505800 -12.373300 FIX
    TERTO 30.104167 -12.717222 FIX
    LZR 29.166000 -13.510720 VOR
    BETAN 28.410250 -14.251890 FIX
    CANIS 27.999833 -14.648167 FIX
    LALTO 27.698111 -15.003972 FIX
    SORAP 48.522000 0.635000 FIX
    BAKUP 44.413000 -4.436000 FIX
    MOSEN 41.787000 -6.561000 FIX
    OSLAD 35.967000 -8.314000 FIX
    LORTA 49.416000 3.230000 FIX
    LAGOR 46.500000 -1.844000 FIX
    DESAB 45.830000 -2.959000 FIX
    ATLEN 44.505000 -4.948000 FIX
    BEXAL 35.967000 -11.448000 FIX
    SAMAR 30.899722 -14.415556 FIX
    ISORU 28.627000 -15.236139 FIX
    TODKO 28.316667 -15.345222 FIX
    GDV 28.077083 -15.429000 VOR
    XIBUS 27.958667 -15.295722 FIX
    BAFEM 27.831000 -15.152500 FIX
    """
}
