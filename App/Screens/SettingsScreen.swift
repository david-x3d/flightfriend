import SwiftUI

struct SettingsScreen: View {
    @State private var trackUp = false
    @State private var warnings = true
    @State private var recording = true

    var body: some View {
        Split {
            Panel(title: "set_openaip") {
                Text("set_openaip_text").font(.system(size: 15)).foregroundStyle(Ink.muted)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Image(systemName: "key.fill").foregroundStyle(Ink.touch)
                    Text("set_key_placeholder").foregroundStyle(Ink.muted)
                    Spacer()
                }
                .font(.system(size: 17))
                .padding(.horizontal, 14).frame(height: 54)
                .background(Ink.raised, in: RoundedRectangle(cornerRadius: 10))
                TouchButton(title: "set_key_test", symbol: "checkmark.shield")
            }
            Panel(title: "nav_map") {
                toggle("set_track_up", $trackUp)
                toggle("set_terrain_warnings", $warnings)
                toggle("set_recording", $recording)
            }
        } second: {
            Panel(title: "set_offline") {
                offline("set_airports", "building.2.fill", 12)
                offline("set_airspaces", "square.dashed", 8)
                offline("set_navaids", "hexagon", 2)
                offline("set_elevation", "mountain.2.fill", 640)
                offline("set_basemap", "map.fill", 310)
                TouchButton(title: "set_download", symbol: "arrow.down.circle", kind: .primary)
            }
            Panel(title: "set_sources") {
                source("set_airports_airspaces", "openAIP")
                source("nav_weather", "aviationweather.gov")
                source("set_elevation", "Copernicus DEM")
            }
        }
    }

    private func toggle(_ title: LocalizedStringKey, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) { Text(title).font(.system(size: 17)) }.frame(minHeight: 48).tint(Ink.touch)
    }

    private func offline(_ title: LocalizedStringKey, _ symbol: String, _ megabytes: Double) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 18)).foregroundStyle(Ink.muted).frame(width: 28)
            Text(title).font(.system(size: 17))
            Spacer()
            Text(verbatim: Fmt.number(megabytes)).font(.readout(17))
            Text("unit_mb").font(.system(size: 14)).foregroundStyle(Ink.muted)
            Image(systemName: "checkmark.circle.fill").font(.system(size: 20)).foregroundStyle(Ink.ok)
        }
        .frame(minHeight: 40)
    }

    private func source(_ title: LocalizedStringKey, _ name: String) -> some View {
        Row(label: title, value: name).frame(minHeight: 28)
    }
}
