import SwiftUI

struct PlanScreen: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    private let empty = Launch.phase == .unplanned

    var body: some View {
        if empty { search } else { finished }
    }

    // MARK: Empty plan and waypoint search

    private var search: some View {
        Split(secondWidth: 400) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").font(.system(size: 20, weight: .bold)).foregroundStyle(Ink.touch)
                Text(verbatim: "X").font(.system(size: 22, weight: .semibold))
                Rectangle().fill(Ink.touch).frame(width: 2, height: 26).padding(.leading, -10)
                Spacer()
                Image(systemName: "xmark.circle.fill").font(.system(size: 20)).foregroundStyle(Ink.muted)
            }
            .padding(.horizontal, 16).frame(height: 60)
            .background(Ink.raised, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Ink.touch, lineWidth: 2))
            Panel(title: "plan_results") {
                VStack(spacing: 0) {
                    ForEach(SampleFlight.airfields.prefix(6)) { f in
                        result(f)
                        if f.id != "XHOH" && f.id != SampleFlight.airfields[5].id { Divider().overlay(Ink.line) }
                    }
                }
            }
        } second: {
            Panel(title: "plan_empty_title") {
                Text("plan_empty_text").font(.system(size: 16)).foregroundStyle(Ink.muted)
                    .fixedSize(horizontal: false, vertical: true)
                TouchButton(title: "plan_pick_map", symbol: "map")
                TouchButton(title: "plan_load", symbol: "folder")
            }
            Panel(title: "plan_aircraft") {
                Row(label: "ac_registration", value: SampleFlight.registration)
                Row(label: "ab_tas", value: Fmt.number(SampleFlight.trueAirspeed), unit: "unit_kt")
                Row(label: "ac_cruise_flow", value: Fmt.number(SampleFuel.cruiseFlow), unit: "unit_lh")
            }
        }
    }

    private func result(_ f: SampleFlight.Airfield) -> some View {
        HStack(spacing: 14) {
            Image(systemName: f.controlled ? "airplane.circle.fill" : "airplane.circle")
                .font(.system(size: 26)).foregroundStyle(Ink.touch)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: f.ident).font(.system(size: 19, weight: .bold))
                Text(verbatim: f.name).font(.system(size: 15)).foregroundStyle(Ink.muted)
            }
            Spacer()
            Text(verbatim: Fmt.number(hypot(f.x, f.y), 1)).font(.readout(17))
            Text("unit_nm").font(.system(size: 14)).foregroundStyle(Ink.muted)
            Image(systemName: "plus").font(.system(size: 19, weight: .bold)).foregroundStyle(Ink.touch)
                .frame(width: 48, height: 48)
        }
        .padding(.vertical, 9)
    }

    // MARK: Finished plan

    private var fuel: SampleFuel { SampleFuel(block: SampleFuel.block) }

    private var finished: some View {
        Split(secondWidth: 290) {
            HStack(spacing: 10) {
                TouchButton(title: "plan_direct", symbol: "arrow.turn.up.right", kind: .primary)
                TouchButton(title: "plan_add", symbol: "magnifyingglass")
                TouchButton(title: "plan_save", symbol: "square.and.arrow.down")
                TouchButton(title: "plan_load", symbol: "folder")
            }
            Panel(title: "plan_legs") {
                if sizeClass == .regular { table } else { cards }
            }
            Panel(title: "plan_assumptions") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), alignment: .leading)], alignment: .leading, spacing: 12) {
                    Readout(label: "ab_tas", value: Fmt.number(SampleFlight.trueAirspeed), unit: "unit_kt", size: 24)
                    Readout(label: "plan_wind", value: Fmt.course(SampleFlight.windFrom) + " / " + Fmt.number(SampleFlight.windSpeed),
                            unit: "unit_kt", size: 24)
                    Readout(label: "plan_altitude", value: Fmt.number(SampleFlight.cruiseAltitude), unit: "unit_ft", size: 24)
                    Readout(label: "plan_variation", value: Fmt.number(SampleFlight.variation) + "° E", size: 24)
                }
            }
        } second: {
            Panel(title: "plan_total") {
                Readout(label: "ab_eta", value: Fmt.utc(SampleFlight.eta), size: 40)
                Row(label: "plan_eta_local", value: Fmt.local(SampleFlight.eta))
                Row(label: "ab_etd", value: Fmt.utc(SampleFlight.departure))
                Row(label: "ab_ete", value: Fmt.duration(minutes: SampleFlight.totalMinutes))
                Row(label: "plan_distance", value: Fmt.number(SampleFlight.totalNM, 1), unit: "unit_nm")
            }
            Panel(title: "plan_fuel") {
                Row(label: "map_block", value: Fmt.number(fuel.block, 1), unit: "unit_l")
                Row(label: "fuel_used", value: Fmt.number(fuel.used, 1), unit: "unit_l")
                Row(label: "fuel_reserve", value: Fmt.number(fuel.reserve, 1), unit: "unit_l")
                Row(label: "fuel_landing", value: Fmt.number(fuel.landing, 1), unit: "unit_l", color: Ink.ok)
                Row(label: "ab_endurance", value: Fmt.duration(minutes: fuel.enduranceMinutes))
            }
        }
    }

    private let columns: [LocalizedStringKey] = ["ab_tc", "ab_mc", "ab_wca", "ab_hdg", "ab_dis", "ab_gs", "ab_ete", "ab_eta", "plan_fuel"]

    private func values(_ leg: SampleFlight.Leg) -> [String] {
        [Fmt.course(leg.trueCourse), Fmt.course(leg.magneticCourse), "+" + Fmt.number(leg.windCorrection) + "°",
         Fmt.course(leg.heading), Fmt.number(leg.nm, 1), Fmt.number(leg.groundSpeed),
         Fmt.duration(minutes: leg.minutes), Fmt.utc(SampleFlight.at(minute: leg.endMinute)), Fmt.number(leg.liters, 1)]
    }

    private var table: some View {
        Grid(alignment: .trailing, horizontalSpacing: 8, verticalSpacing: 0) {
            GridRow {
                Text("plan_to").gridColumnAlignment(.leading)
                ForEach(columns.indices, id: \.self) { i in Text(columns[i]).frame(maxWidth: .infinity, alignment: .trailing) }
            }
            .font(.system(size: 14, weight: .semibold)).foregroundStyle(Ink.muted).padding(.bottom, 8)
            ForEach(SampleFlight.legs) { leg in
                Divider().overlay(Ink.line)
                GridRow {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: leg.to).font(.system(size: 19, weight: .bold)).foregroundStyle(leg.to == "EICHE" ? Ink.route : Ink.text)
                        Text(verbatim: leg.from).font(.system(size: 13)).foregroundStyle(Ink.muted)
                    }
                    let row = values(leg)
                    ForEach(row.indices, id: \.self) { i in Text(verbatim: row[i]).font(.readout(18)).fixedSize() }
                }
                .frame(height: 66)
            }
            Divider().overlay(Ink.line)
            Text("plan_units").font(.system(size: 13)).foregroundStyle(Ink.muted)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10)
        }
    }

    private var cards: some View {
        VStack(spacing: 14) {
            ForEach(SampleFlight.legs) { leg in
                let row = values(leg)
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: leg.from + " → " + leg.to).font(.system(size: 18, weight: .bold))
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 4), spacing: 8) {
                        ForEach(row.indices, id: \.self) { i in Readout(label: columns[i], value: row[i], size: 18) }
                    }
                }
            }
        }
    }
}
