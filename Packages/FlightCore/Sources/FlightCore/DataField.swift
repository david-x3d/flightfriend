import Foundation

/// Everything a pilot can place in a data field on the map.
public enum DataFieldKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case groundSpeed, track, heading, altitude, verticalSpeed, heightAboveGround
    case nextIdent, nextDistance, nextBearing, desiredTrack, crossTrack, nextEte, nextEta
    case destinationIdent, destinationDistance, destinationBearing, destinationEte, destinationEta, destinationEtaLocal
    case fuelRemaining, fuelAtDestination, endurance
    case timeUtc, timeLocal, timeDeparture, timeDestination, flightTime, gpsAccuracy

    public var id: String { rawValue }

    public enum Group: String, CaseIterable, Identifiable, Sendable {
        case motion, next, destination, fuel, time
        public var id: String { rawValue }
        public var fields: [DataFieldKind] {
            switch self {
            case .motion: [.groundSpeed, .track, .heading, .altitude, .verticalSpeed, .heightAboveGround, .gpsAccuracy]
            case .next: [.nextIdent, .nextDistance, .nextBearing, .desiredTrack, .crossTrack, .nextEte, .nextEta]
            case .destination: [.destinationIdent, .destinationDistance, .destinationBearing, .destinationEte, .destinationEta, .destinationEtaLocal]
            case .fuel: [.fuelRemaining, .fuelAtDestination, .endurance]
            case .time: [.timeUtc, .timeDeparture, .timeDestination, .timeLocal, .flightTime]
            }
        }
    }
}

public enum DataFieldValue: Hashable, Sendable {
    case knots(Double), feet(Double), feetPerMinute(Double), nauticalMiles(Double), meters(Double)
    case degreesMagnetic(Double), duration(minutes: Double), utc(Date), local(Date), zoned(Date, TimeZone), fuel(Double, FuelUnit), ident(String)
    case offset(Double)
}

public struct FlightSnapshot: Sendable {
    public var fix: Fix?
    public var progress: RouteProgress?
    public var magneticHeading: Double?
    public var verticalSpeed: Double?
    public var terrainFt: Double?
    public var fuelRemaining: Double?
    public var fuelUnit = FuelUnit.liters
    public var cruiseFlow = 0.0
    public var takeoff: Date?
    public var departureZone: TimeZone?
    public var destinationZone: TimeZone?
    public var now: Date

    public init(now: Date) { self.now = now }

    /// Nil means "no value": show dashes, never a guess.
    public func value(_ kind: DataFieldKind) -> DataFieldValue? {
        let variation = fix.map { MagneticModel.declination(at: $0.coordinate, altitudeFt: $0.altitudeFt, date: now) } ?? 0
        func magnetic(_ t: Double?) -> DataFieldValue? { t.map { .degreesMagnetic(Geo.normalize($0 - variation)) } }
        switch kind {
        case .groundSpeed: return fix?.groundSpeed.map { .knots($0) }
        case .track: return magnetic(fix?.track)
        case .heading: return magneticHeading.map { .degreesMagnetic($0) }
        case .altitude: return fix.flatMap { $0.verticalAccuracyM >= 0 ? .feet($0.altitudeFt) : nil }
        case .verticalSpeed: return verticalSpeed.map { .feetPerMinute($0) }
        case .heightAboveGround:
            guard let fix, let terrainFt, fix.verticalAccuracyM >= 0 else { return nil }
            return .feet(fix.altitudeFt - terrainFt)
        case .gpsAccuracy: return fix.map { .meters($0.horizontalAccuracyM) }
        case .nextIdent: return progress.map { .ident($0.next.ident) }
        case .nextDistance: return progress.map { .nauticalMiles($0.next.distance) }
        case .nextBearing: return magnetic(progress?.next.trueBearing)
        case .desiredTrack: return magnetic(progress?.desiredTrack)
        case .crossTrack: return progress.map { .offset($0.crossTrack) }
        case .nextEte: return progress?.next.minutes.map { .duration(minutes: $0) }
        case .nextEta: return progress?.next.eta.map { .utc($0) }
        case .destinationIdent: return progress.map { .ident($0.destination.ident) }
        case .destinationDistance: return progress.map { .nauticalMiles($0.destination.distance) }
        case .destinationBearing: return magnetic(progress?.destination.trueBearing)
        case .destinationEte: return progress?.destination.minutes.map { .duration(minutes: $0) }
        case .destinationEta: return progress?.destination.eta.map { .utc($0) }
        case .destinationEtaLocal: return progress?.destination.eta.map { .local($0) }
        case .fuelRemaining: return fuelRemaining.map { .fuel($0, fuelUnit) }
        case .fuelAtDestination:
            guard let fuelRemaining, let m = progress?.destination.minutes else { return nil }
            return .fuel(fuelRemaining - m / 60 * cruiseFlow, fuelUnit)
        case .endurance:
            guard let fuelRemaining, cruiseFlow > 0 else { return nil }
            return .duration(minutes: fuelRemaining / cruiseFlow * 60)
        case .timeUtc: return .utc(now)
        case .timeLocal: return .local(now)
        case .timeDeparture: return departureZone.map { .zoned(now, $0) }
        case .timeDestination: return destinationZone.map { .zoned(now, $0) }
        case .flightTime: return takeoff.map { .duration(minutes: now.timeIntervalSince($0) / 60) }
        }
    }
}
