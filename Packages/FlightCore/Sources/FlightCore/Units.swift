/// How a value is shown: multiply the internal value by the factor.
public struct UnitScale: Hashable, Sendable {
    public let symbol: String
    public let factor: Double
    public let digits: Int
    public init(_ symbol: String, _ factor: Double, _ digits: Int = 0) { self.symbol = symbol; self.factor = factor; self.digits = digits }
    public func show(_ base: Double) -> Double { base * factor }
    public func base(_ shown: Double) -> Double { shown / factor }
}

/// Units the pilot wants to see. Calculations always use knots, nautical miles, feet and metres of runway.
public struct UnitSettings: Codable, Hashable, Sendable {
    public enum Speed: String, Codable, CaseIterable, Sendable {
        case knots = "kt", kilometers = "km/h", miles = "mph", meters = "m/s"
        var perKnot: Double {
            switch self {
            case .knots: 1
            case .kilometers: 1.852
            case .miles: 1.852 / 1.609344
            case .meters: 1.852 / 3.6
            }
        }
        public var scale: UnitScale { UnitScale(rawValue, perKnot, self == .meters ? 1 : 0) }
        /// Nobody flies by metres per second, but wind is often given that way.
        public static let forFlight: [Speed] = [.knots, .kilometers, .miles]
    }
    public enum Distance: String, Codable, CaseIterable, Sendable {
        case nautical = "NM", kilometers = "km", miles = "mi"
        public var scale: UnitScale { UnitScale(rawValue, self == .nautical ? 1 : self == .kilometers ? 1.852 : 1.852 / 1.609344, 1) }
    }
    public enum Altitude: String, Codable, CaseIterable, Sendable {
        case feet = "ft", meters = "m"
        public var scale: UnitScale { UnitScale(rawValue, self == .feet ? 1 : 0.3048) }
    }
    public enum VerticalSpeed: String, Codable, CaseIterable, Sendable {
        case feet = "fpm", meters = "m/s"
        public var scale: UnitScale { self == .feet ? UnitScale(rawValue, 1) : UnitScale(rawValue, 0.3048 / 60, 1) }
    }
    public enum Length: String, Codable, CaseIterable, Sendable {
        case meters = "m", feet = "ft"
        public var scale: UnitScale { UnitScale(rawValue, self == .meters ? 1 : 1 / 0.3048) }
    }
    public enum Visibility: String, Codable, CaseIterable, Sendable { case metric = "km", miles = "mi" }
    public enum Pressure: String, Codable, CaseIterable, Sendable {
        case hectopascal = "hPa", inches = "inHg"
        public var scale: UnitScale { self == .hectopascal ? UnitScale(rawValue, 1) : UnitScale(rawValue, 1 / 33.8638866667, 2) }
    }
    public enum Temperature: String, Codable, CaseIterable, Sendable {
        case celsius = "°C", fahrenheit = "°F"
        public func show(_ celsius: Double) -> Double { self == .celsius ? celsius : celsius * 1.8 + 32 }
    }

    public var speed = Speed.knots, wind = Speed.knots
    public var distance = Distance.nautical
    public var altitude = Altitude.feet
    public var verticalSpeed = VerticalSpeed.feet
    public var runway = Length.meters
    public var visibility = Visibility.metric
    public var pressure = Pressure.hectopascal
    public var temperature = Temperature.celsius
    /// Nil means the unit of the aircraft profile.
    public var fuel: FuelUnit?
    public var mass: MassUnit?

    public init() {}

    public static let aviation = UnitSettings()
    public static var metric: UnitSettings {
        var u = UnitSettings()
        u.speed = .kilometers; u.wind = .kilometers; u.distance = .kilometers; u.altitude = .meters; u.verticalSpeed = .meters
        u.fuel = .liters; u.mass = .kilograms
        return u
    }

    public func fuelScale(_ unit: FuelUnit) -> UnitScale {
        let shown = fuel ?? unit
        return UnitScale(shown.rawValue, unit.convert(1, to: shown), shown == .liters ? 0 : 1)
    }
    public func massScale(_ unit: MassUnit) -> UnitScale {
        let shown = mass ?? unit
        return UnitScale(shown.label, shown == unit ? 1 : shown == .pounds ? 1 / 0.45359237 : 0.45359237)
    }
}
