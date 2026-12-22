import Foundation

/// Usual loading of one aircraft. Plans without any load start with it.
public enum StandardLoads {
    public static let registration = "9H-EWG"
    static let kilograms: [String: Double] = [
        "Kabine vorne (Reihe 1-10)": 5040, "Kabine Mitte (Reihe 11-20)": 5040, "Kabine hinten (Reihe 21-30)": 5040,
        "Gepäck 1 (vorne)": 1000, "Gepäck 3 (hinten)": 800, "Gepäck 4 (hinten)": 500, "Gepäck 5 (ganz hinten)": 0,
    ]

    /// In the order of the stations. Nil for other aircraft, and when a station is missing, renamed or repeated,
    /// because a load in the wrong place would give a wrong balance.
    public static func loads(for aircraft: Aircraft) -> [Double]? {
        guard aircraft.identity.registration.trimmingCharacters(in: .whitespaces).uppercased() == registration, let b = aircraft.balance,
              b.stations.count == kilograms.count, Set(b.stations.map(\.name)) == Set(kilograms.keys) else { return nil }
        return b.stations.map { b.massUnit.fromKilograms(kilograms[$0.name] ?? 0) }
    }

    /// Changes only the loads, and only when none is entered yet.
    public static func fill(_ plan: FlightPlan, for aircraft: Aircraft) -> FlightPlan {
        guard (plan.loads ?? []).allSatisfy({ $0 == 0 }), let loads = loads(for: aircraft) else { return plan }
        var plan = plan
        plan.loads = loads
        return plan
    }
}
