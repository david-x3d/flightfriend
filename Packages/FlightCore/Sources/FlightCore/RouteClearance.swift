/// Where a planned vertical profile gets too close to the terrain.
public struct RouteClearance: Equatable, Sendable {
    public struct Sample: Sendable {
        public var distance: Double, altitudeFt: Double, groundFt: Double?
        public init(distance: Double, altitudeFt: Double, groundFt: Double?) {
            self.distance = distance; self.altitudeFt = altitudeFt; self.groundFt = groundFt
        }
    }

    /// First distance in NM with less than 1000 ft of clearance, ignoring 5 NM around departure and destination.
    public let low: Double?
    /// First distance in NM where the profile is at or below the terrain, ignoring 2 NM around departure and destination.
    public let impact: Double?

    public init(samples: [Sample], routeDistance: Double) {
        func first(below limit: Double, margin: Double) -> Double? {
            samples.first { s in
                guard let ground = s.groundFt, s.distance > margin, s.distance < routeDistance - margin else { return false }
                return s.altitudeFt - ground < limit
            }?.distance
        }
        low = first(below: 1000, margin: 5)
        impact = first(below: 1, margin: 2)
    }
}
