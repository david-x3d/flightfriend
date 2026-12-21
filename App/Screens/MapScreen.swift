import SwiftUI

struct MapScreen: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var trackUp = Launch.state == "trackup"
    @State private var zoom = 1.0
    @State private var pan = CGSize.zero
    @State private var dragStart: CGSize?
    @State private var selected = Launch.state == "trackup" ? nil : SampleFlight.airfields.first { $0.ident == "XSEE" }
    @State private var showsAirspaces = true

    private let grounded = Launch.phase == .planned
    private var wide: Bool { sizeClass == .regular }
    private var ship: SampleFlight.Aircraft { grounded ? SampleFlight.parked : SampleFlight.cruising }
    private var fuel: SampleFuel { SampleFuel(block: SampleFuel.block) }

    private var projection: MapProjection {
        if grounded {
            return MapProjection(scale: (wide ? 11.2 : 5) * zoom, rotation: 0, pan: pan,
                                 anchor: CGPoint(x: wide ? 0.53 : 0.5, y: 0.5), center: CGPoint(x: 29, y: -21))
        }
        return MapProjection(scale: (wide ? (trackUp ? 17 : 13) : 8.2) * zoom, rotation: trackUp ? ship.trueTrack : 0, pan: pan,
                             anchor: trackUp ? CGPoint(x: 0.5, y: 0.66) : CGPoint(x: 0.46, y: 0.42),
                             center: CGPoint(x: ship.x, y: ship.y))
    }

    var body: some View {
        VStack(spacing: 0) {
            dataStrip
            GeometryReader { geo in
                MapCanvas(projection: projection, ship: ship, selected: selected?.ident,
                          showsAirspaces: showsAirspaces, activeLeg: grounded ? 0 : 1)
                    .contentShape(Rectangle())
                    .gesture(DragGesture().onChanged { g in
                        let start = dragStart ?? pan
                        dragStart = start
                        pan = CGSize(width: start.width + g.translation.width, height: start.height + g.translation.height)
                    }.onEnded { _ in dragStart = nil })
                    .onTapGesture { tap in
                        selected = SampleFlight.airfields.first {
                            let p = projection.point($0.x, $0.y, in: geo.size)
                            return hypot(p.x - tap.x, p.y - tap.y) < 34
                        }
                    }
            }
            .overlay(alignment: .trailing) { controls }
            .overlay(alignment: .bottomLeading) {
                if let selected {
                    AirfieldCard(field: selected) { self.selected = nil }
                        .frame(maxWidth: wide ? 350 : .infinity).padding(wide ? 16 : 10)
                }
            }
        }
    }

    private var dataStrip: some View {
        HStack(alignment: .top, spacing: 0) {
            if grounded {
                cell("ab_etd", Fmt.utc(SampleFlight.departure), nil)
                cell("plan_distance", Fmt.number(SampleFlight.totalNM, 1), "unit_nm")
                cell("ab_ete", Fmt.duration(minutes: SampleFlight.totalMinutes), nil)
                if wide {
                    cell("map_block", Fmt.number(fuel.block), "unit_l")
                    cell("map_gps_alt", Fmt.number(ship.altitude), "unit_ft")
                    cell("ab_gs", Fmt.number(ship.groundSpeed), "unit_kt")
                }
            } else {
                cell("ab_gs", Fmt.number(ship.groundSpeed), "unit_kt")
                cell("ab_trk", Fmt.course(ship.magneticTrack), nil)
                cell("map_gps_alt", Fmt.number(ship.altitude), "unit_ft")
                if wide {
                    cell("map_next", SampleFlight.next.ident, nil, Ink.route)
                    cell("ab_dis", Fmt.number(SampleFlight.nextNM, 1), "unit_nm")
                    cell("ab_ete", Fmt.duration(minutes: SampleFlight.nextMinutes), nil)
                }
                cell("fuel_left", Fmt.number(fuel.now), "unit_l")
            }
        }
        .padding(.vertical, 8)
        .background(Ink.bg)
    }

    private func cell(_ label: LocalizedStringKey, _ value: String, _ unit: LocalizedStringKey?,
                      _ color: Color = Ink.text) -> some View {
        Readout(label: label, value: value, unit: unit, size: wide ? 34 : 26, color: color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, wide ? 18 : 12)
    }

    private var controls: some View {
        VStack(spacing: 10) {
            Button { trackUp.toggle(); pan = .zero } label: {
                VStack(spacing: 2) {
                    Image(systemName: "location.north.fill").font(.system(size: 19, weight: .bold))
                        .rotationEffect(.degrees(trackUp ? -ship.trueTrack : 0))
                    Text(trackUp ? "map_track_up" : "map_north_up").font(.system(size: 11, weight: .bold))
                        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                }
                .mapButton()
            }
            icon("location.fill", "map_center") { pan = .zero; zoom = 1 }
            icon("square.3.layers.3d", "map_layers") { showsAirspaces.toggle() }
            icon("plus", "map_zoom_in") { zoom = min(4, zoom * 1.4) }
            icon("minus", "map_zoom_out") { zoom = max(0.5, zoom / 1.4) }
        }
        .buttonStyle(.plain)
        .padding(.trailing, wide ? 14 : 8)
    }

    private func icon(_ symbol: String, _ label: LocalizedStringKey, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 21, weight: .semibold)).mapButton()
        }
        .accessibilityLabel(Text(label))
    }
}

private extension View {
    func mapButton() -> some View {
        frame(width: 58, height: 58)
            .foregroundStyle(Ink.touch)
            .background(Ink.panel.opacity(0.94), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct AirfieldCard: View {
    let field: SampleFlight.Airfield
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: field.ident).font(.system(size: 24, weight: .bold))
                Text(verbatim: field.name).font(.system(size: 17)).foregroundStyle(Ink.muted)
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 17, weight: .bold)).foregroundStyle(Ink.touch)
                        .frame(width: 44, height: 30).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(Text("common_close"))
            }
            Row(label: field.controlled ? "map_tower" : "map_radio", value: Fmt.frequency(119.005), unit: "unit_mhz")
            if field.controlled { Row(label: "map_atis", value: Fmt.frequency(127.105), unit: "unit_mhz") }
            Row(label: "map_runway", value: runway, unit: "unit_m")
            Row(label: "map_elevation", value: Fmt.number(1505), unit: "unit_ft")
            HStack(spacing: 10) {
                TouchButton(title: "plan_direct", symbol: "arrow.turn.up.right", kind: .primary)
                TouchButton(title: "map_add", symbol: "plus")
            }
        }
        .padding(16)
        .background(Ink.panel.opacity(0.97), in: RoundedRectangle(cornerRadius: 16))
    }

    private var runway: String {
        let a = Int(field.runway / 10)
        return String(format: "%02d/%02d", a, a + 18) + "   " + Fmt.number(1200) + " × " + Fmt.number(30)
    }
}
