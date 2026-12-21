import SwiftUI

struct AircraftScreen: View {
    private enum Mode { case list, data, safety }
    @State private var mode: Mode = Launch.state == "data" ? .data : Launch.state == "safety" ? .safety : .list

    var body: some View {
        switch mode {
        case .list: list
        case .data: editor { dataForm }
        case .safety: editor { safetyForm }
        }
    }

    // MARK: List

    private var list: some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack(spacing: 10) {
                    TouchButton(title: "ac_add", symbol: "plus", kind: .primary) { mode = .data }
                    TouchButton(title: "ac_import", symbol: "square.and.arrow.down")
                    TouchButton(title: "ac_export", symbol: "square.and.arrow.up")
                }
                Button { mode = .data } label: { card }.buttonStyle(.plain)
            }
            .padding(16)
        }
    }

    private var card: some View {
        Panel {
            HStack(spacing: 16) {
                Image(systemName: "airplane").font(.system(size: 34)).foregroundStyle(Ink.bg)
                    .frame(width: 72, height: 72).background(Ink.touch, in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: SampleFlight.registration).font(.system(size: 30, weight: .bold))
                    Text(verbatim: "Demo 172 · C172").font(.system(size: 18)).foregroundStyle(Ink.muted)
                }
                Spacer()
                Label("ac_active", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 17, weight: .semibold)).foregroundStyle(Ink.ok)
                Image(systemName: "chevron.right").font(.system(size: 20, weight: .bold)).foregroundStyle(Ink.touch)
            }
            Divider().overlay(Ink.line)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)], alignment: .leading, spacing: 14) {
                Readout(label: "ab_tas", value: Fmt.number(110), unit: "unit_kt")
                Readout(label: "ac_cruise_flow", value: Fmt.number(32), unit: "unit_lh")
                Readout(label: "ac_usable", value: Fmt.number(200), unit: "unit_l")
                Readout(label: "ac_ceiling", value: Fmt.number(13000), unit: "unit_ft")
                Readout(label: "ac_home", value: "XNOR")
            }
        }
    }

    // MARK: Editor

    private func editor<Form: View>(@ViewBuilder form: () -> Form) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                TouchButton(title: "nav_aircraft", symbol: "chevron.left", fills: false) { mode = .list }
                HStack(spacing: 4) {
                    tab("ac_tab_data", .data)
                    tab("ac_tab_safety", .safety)
                }
                .padding(4).background(Ink.raised, in: RoundedRectangle(cornerRadius: 12))
                TouchButton(title: "plan_save", symbol: "checkmark", kind: .primary, fills: false) { mode = .list }
            }
            .padding(.horizontal, 16).padding(.top, 12)
            form()
        }
    }

    private func tab(_ title: LocalizedStringKey, _ target: Mode) -> some View {
        Button { mode = target } label: {
            Text(title).font(.system(size: 16, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(mode == target ? Ink.bg : Ink.touch)
                .frame(maxWidth: .infinity).frame(height: 44)
                .background(mode == target ? Ink.touch : .clear, in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
    }

    private var dataForm: some View {
        Split {
            Panel(title: "ac_identity") {
                pair { Field(label: "ac_registration", value: SampleFlight.registration) } _: { Field(label: "ac_icao_type", value: "C172") }
                Field(label: "ac_model", value: "Demo 172")
                pair { Field(label: "ac_wake", value: "L") } _: { Field(label: "ac_home", value: "XNOR") }
                Field(label: "ac_colors", value: String(localized: "ac_colors_sample"))
                pair { Field(label: "ac_operator", value: "Demo") } _: { Field(label: "ac_mode_s", value: "000000") }
            }
        } second: {
            Panel(title: "ac_performance") {
                pair { Field(label: "ac_tas", value: Fmt.number(110), unit: "unit_kt") } _: {
                    Field(label: "ac_ceiling", value: Fmt.number(13000), unit: "unit_ft")
                }
                HStack(spacing: 10) {
                    Field(label: "ac_climb_ias", value: Fmt.number(75), unit: "unit_kt")
                    Field(label: "ac_climb_rate", value: Fmt.number(415), unit: "unit_fpm")
                    Field(label: "ac_climb_flow", value: Fmt.number(40), unit: "unit_lh")
                }
                HStack(spacing: 10) {
                    Field(label: "ac_cruise_flow", value: Fmt.number(32), unit: "unit_lh")
                    Field(label: "ac_descent_rate", value: Fmt.number(250), unit: "unit_fpm")
                    Field(label: "ac_descent_flow", value: Fmt.number(20), unit: "unit_lh")
                }
            }
            Panel(title: "ac_fuel") {
                HStack(spacing: 10) {
                    Field(label: "ac_fuel_grade", value: "AVGAS 100LL")
                    Field(label: "ac_fuel_unit", value: "L")
                    Field(label: "ac_usable", value: Fmt.number(200), unit: "unit_l")
                }
                pair { Field(label: "fuel_taxi", value: Fmt.number(4), unit: "unit_l") } _: {
                    Field(label: "ac_reserve", value: Fmt.number(45), unit: "unit_min")
                }
            }
        }
    }

    private func pair<A: View, B: View>(@ViewBuilder _ a: () -> A, @ViewBuilder _ b: () -> B) -> some View {
        HStack(spacing: 10) { a(); b() }
    }

    private var safetyForm: some View {
        Split {
            Panel(title: "ac_safety") {
                checks("ac_radio", [("ab_uhf", false), ("ab_vhf", true), ("ab_elt", true)])
                checks("ac_survival", [("ac_polar", false), ("ac_desert", false), ("ac_maritime", false), ("ac_jungle", false)])
                checks("ac_jackets", [("ac_carried", true), ("ac_light", true), ("ac_fluorescein", false), ("ab_uhf_short", false), ("ab_vhf_short", false)])
                HStack(spacing: 10) {
                    Field(label: "ac_dinghies", value: "0")
                    Field(label: "ac_seats", value: "0")
                    Field(label: "ac_covered", value: "—")
                    Field(label: "ac_dinghy_color", value: "—")
                }
                checks("ac_other", [("ac_extinguisher", true), ("ac_first_aid", true), ("ac_oxygen", false), ("ac_parachute", false)])
            }
        } second: {
            Panel(title: "ac_json") {
                Banner(symbol: "exclamationmark.triangle.fill", title: "ac_json_error_title", detail: "ac_json_error_detail", color: Ink.caution)
                Text(verbatim: "leistung.steigen.rate_fpm").font(.system(size: 15, design: .monospaced)).foregroundStyle(Ink.muted)
                Text("ac_json_unchanged").font(.system(size: 15)).foregroundStyle(Ink.muted)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    TouchButton(title: "ac_import", symbol: "square.and.arrow.down", kind: .primary)
                    TouchButton(title: "ac_export", symbol: "square.and.arrow.up")
                }
            }
            Panel(title: "ac_equipment") {
                pair { Field(label: "ac_item10a", value: "SFG") } _: { Field(label: "ac_item10b", value: "S") }
                pair { Field(label: "ac_pbn", value: "—") } _: { Field(label: "ac_item18", value: "RMK/DEMO") }
            }
        }
    }

    private func checks(_ title: LocalizedStringKey, _ items: [(LocalizedStringKey, Bool)]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Ink.muted)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 142), alignment: .leading)], alignment: .leading, spacing: 0) {
                ForEach(items.indices, id: \.self) { i in Check(label: items[i].0, on: items[i].1) }
            }
        }
    }
}
