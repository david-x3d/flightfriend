import SwiftUI

enum Screen: String, CaseIterable, Identifiable {
    case map, vision, plan, fuel, weather, log, aircraft, settings
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .map: "nav_map"
        case .vision: "nav_vision"
        case .plan: "nav_plan"
        case .fuel: "nav_fuel"
        case .weather: "nav_weather"
        case .log: "nav_log"
        case .aircraft: "nav_aircraft"
        case .settings: "nav_settings"
        }
    }

    var symbol: String {
        switch self {
        case .map: "map.fill"
        case .vision: "mountain.2.fill"
        case .plan: "point.topleft.down.to.point.bottomright.curvepath.fill"
        case .fuel: "fuelpump.fill"
        case .weather: "cloud.sun.fill"
        case .log: "chart.xyaxis.line"
        case .aircraft: "airplane"
        case .settings: "gearshape.fill"
        }
    }

    /// Screens reachable directly from the phone's bottom bar.
    static let phoneBar: [Screen] = [.map, .vision, .plan, .fuel, .weather]
    static let phoneMore: [Screen] = [.log, .aircraft, .settings]
}

struct RootView: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var screen = Launch.screen

    var body: some View {
        Group {
            if sizeClass == .regular {
                HStack(spacing: 0) {
                    rail
                    VStack(spacing: 0) {
                        FlightLineHeader()
                        content
                    }
                    .ignoresSafeArea(edges: .bottom)
                }
            } else {
                VStack(spacing: 0) {
                    FlightLineHeader()
                    content
                    bar
                }
            }
        }
        .background(Ink.bg.ignoresSafeArea())
        .foregroundStyle(Ink.text)
        .tint(Ink.touch)
    }

    @ViewBuilder private var content: some View {
        Group {
            switch screen {
            case .map: MapScreen()
            case .vision: VisionScreen()
            case .plan: PlanScreen()
            case .fuel: FuelScreen()
            case .weather: WeatherScreen()
            case .log: LogScreen()
            case .aircraft: AircraftScreen()
            case .settings: SettingsScreen()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    private var rail: some View {
        VStack(spacing: 4) {
            ForEach(Screen.allCases) { item in
                if item == .aircraft { Spacer(minLength: 8) }
                Button { screen = item } label: {
                    navLabel(item.symbol, item.title, active: screen == item)
                        .frame(width: 92, height: 70)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 10)
        .background(Ink.panel.ignoresSafeArea())
    }

    private var bar: some View {
        HStack(spacing: 0) {
            ForEach(Screen.phoneBar) { item in
                Button { screen = item } label: {
                    navLabel(item.symbol, item.title, active: screen == item)
                        .frame(maxWidth: .infinity).frame(height: 60)
                }
                .buttonStyle(.plain)
            }
            Menu {
                ForEach(Screen.phoneMore) { item in
                    Button { screen = item } label: { Label(item.title, systemImage: item.symbol) }
                }
            } label: {
                navLabel("ellipsis", "nav_more", active: Screen.phoneMore.contains(screen))
                    .frame(maxWidth: .infinity).frame(height: 60)
            }
        }
        .padding(.top, 4)
        .background(Ink.panel.ignoresSafeArea())
    }

    private func navLabel(_ symbol: String, _ title: LocalizedStringKey, active: Bool) -> some View {
        VStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 22, weight: .medium)).frame(height: 26)
            Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(active ? Ink.bg : Ink.muted)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(active ? Ink.touch : .clear, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 3)
        .contentShape(Rectangle())
    }
}

/// Launch arguments used by the screenshot tests, e.g. `-screen fuel -state low`.
enum Launch {
    static var screen: Screen {
        Screen(rawValue: UserDefaults.standard.string(forKey: "screen") ?? "") ?? .map
    }
    static var phase: SampleFlight.Phase {
        switch UserDefaults.standard.string(forKey: "phase") {
        case "unplanned": .unplanned
        case "planned": .planned
        case "landed": .landed
        default: .airborne
        }
    }
    static var state: String { UserDefaults.standard.string(forKey: "state") ?? "" }
}
