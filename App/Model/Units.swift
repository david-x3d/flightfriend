import FlightCore
import Observation
import SwiftUI

/// Units chosen in the settings. Every formatter reads them, so all pages change at once.
@Observable
final class Units {
    static let shared = Units()
    static var now: UnitSettings { shared.settings }

    var settings: UnitSettings { didSet { Storage.save(settings, "units.json") } }

    private init() {
        settings = Storage.load(UnitSettings.self, "units.json") ?? .aviation
        if Demo.isOn { settings = UserDefaults.standard.string(forKey: "units") == "metric" ? .metric : .aviation }
    }
}

extension Binding where Value == Double {
    /// The same value in another unit. Leaving a field without a change must not round what is stored.
    func shown(in scale: UnitScale, digits: Int) -> Binding<Double> {
        Binding(get: { scale.show(wrappedValue) }, set: { new in
            let p = pow(10, Double(digits))
            if (new * p).rounded() != (scale.show(wrappedValue) * p).rounded() { wrappedValue = scale.base(new) }
        })
    }
}

extension NumberField {
    /// Field for a value that is stored in the internal unit and entered in the chosen one.
    init(title: LocalizedStringKey, scale: UnitScale, value: Binding<Double>, digits: Int? = nil) {
        let digits = digits ?? scale.digits
        self.init(title: title, unit: scale.symbol, value: value.shown(in: scale, digits: digits), digits: digits)
    }
}

struct UnitsScreen: View {
    var body: some View {
        @Bindable var units = Units.shared
        Form { Group {
            Section {
                Button("unit_preset_aviation", systemImage: "airplane") { units.settings = .aviation }.disabled(units.settings == .aviation)
                Button("unit_preset_metric", systemImage: "ruler") { units.settings = .metric }.disabled(units.settings == .metric)
            }
            Section {
                picker("unit_speed", $units.settings.speed, UnitSettings.Speed.forFlight)
                picker("unit_distance", $units.settings.distance, UnitSettings.Distance.allCases)
                picker("unit_altitude", $units.settings.altitude, UnitSettings.Altitude.allCases)
                picker("unit_vertical", $units.settings.verticalSpeed, UnitSettings.VerticalSpeed.allCases)
            }
            Section {
                picker("unit_wind", $units.settings.wind, UnitSettings.Speed.allCases)
                picker("unit_visibility", $units.settings.visibility, UnitSettings.Visibility.allCases)
                picker("unit_pressure", $units.settings.pressure, UnitSettings.Pressure.allCases)
                picker("unit_temperature", $units.settings.temperature, UnitSettings.Temperature.allCases)
                picker("unit_runway", $units.settings.runway, UnitSettings.Length.allCases)
            }
            Section {
                Picker("unit_fuel", selection: $units.settings.fuel) {
                    Text("unit_as_aircraft").tag(FuelUnit?.none)
                    ForEach(FuelUnit.allCases, id: \.self) { Text(verbatim: $0.rawValue).tag(Optional($0)) }
                }
                Picker("unit_mass", selection: $units.settings.mass) {
                    Text("unit_as_aircraft").tag(MassUnit?.none)
                    ForEach(MassUnit.allCases, id: \.self) { Text(verbatim: $0.label).tag(Optional($0)) }
                }
            } footer: { Text("unit_note") }
        }.glassRows() }
        .pickerStyle(.menu)
        .readableWidth()
        .navigationTitle("unit_title").navigationBarTitleDisplayMode(.inline)
    }

    private func picker<U: Hashable & RawRepresentable>(_ title: LocalizedStringKey, _ value: Binding<U>, _ options: [U]) -> some View where U.RawValue == String {
        Picker(title, selection: value) { ForEach(options, id: \.self) { Text(verbatim: $0.rawValue) } }
    }
}
