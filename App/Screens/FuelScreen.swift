import Charts
import SwiftUI

struct FuelScreen: View {
    @State private var fuel = SampleFuel(block: Launch.state == "low" ? 40 : SampleFuel.block)

    var body: some View {
        Split(secondWidth: 400) {
            if fuel.isLow {
                Banner(symbol: "exclamationmark.triangle.fill", title: "fuel_low_title",
                       detail: "fuel_low_detail \(Fmt.number(-fuel.margin, 1)) \(Fmt.number(fuel.required, 1))", color: Ink.warning)
            } else {
                Banner(symbol: "checkmark.circle.fill", title: "fuel_ok_title",
                       detail: "fuel_ok_detail \(Fmt.number(fuel.margin, 1))", color: Ink.ok)
            }
            Panel(title: "fuel_over_time") { chart.frame(height: 250) }
            Panel(title: "fuel_time") {
                HStack(alignment: .top) {
                    Readout(label: "ab_ete", value: Fmt.duration(minutes: SampleFlight.totalMinutes), size: 34)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Readout(label: "fuel_eta_utc", value: Fmt.utc(SampleFlight.eta), size: 34)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Readout(label: "fuel_eta_local", value: Fmt.local(SampleFlight.eta), size: 34)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        } second: {
            Panel(title: "map_block") {
                HStack(spacing: 12) {
                    step("minus", -5)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(verbatim: Fmt.number(fuel.block)).font(.readout(46, .bold))
                        Text("unit_l").font(.system(size: 20)).foregroundStyle(Ink.muted)
                    }
                    .frame(maxWidth: .infinity)
                    step("plus", 5)
                }
                Text("fuel_usable \(Fmt.number(SampleFuel.usable))").font(.system(size: 14)).foregroundStyle(Ink.muted)
                    .frame(maxWidth: .infinity)
            }
            Panel(title: "fuel_phases") {
                ForEach(fuel.phases) { p in phaseRow(p) }
                Divider().overlay(Ink.line)
                Row(label: "fuel_used", value: Fmt.number(fuel.used, 1), unit: "unit_l")
                Row(label: "fuel_reserve_min \(Fmt.number(SampleFuel.reserveMinutes))", value: Fmt.number(fuel.reserve, 1), unit: "unit_l")
                Row(label: "fuel_required", value: Fmt.number(fuel.required, 1), unit: "unit_l")
                Divider().overlay(Ink.line)
                Row(label: "fuel_landing", value: Fmt.number(fuel.landing, 1), unit: "unit_l", color: fuel.isLow ? Ink.warning : Ink.ok)
                Row(label: "ab_endurance", value: Fmt.duration(minutes: fuel.enduranceMinutes))
            }
        }
    }

    private func step(_ symbol: String, _ delta: Double) -> some View {
        Button { fuel.block = min(SampleFuel.usable, max(25, fuel.block + delta)) } label: {
            Image(systemName: symbol).font(.system(size: 24, weight: .bold)).foregroundStyle(Ink.touch)
                .frame(width: 68, height: 60)
                .background(Ink.raised, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private func phaseRow(_ p: SampleFuel.Phase) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 3).fill(p.color).frame(width: 14, height: 14)
            Text(p.title).font(.system(size: 15))
            Spacer()
            if p.minutes > 0 {
                Text(verbatim: Fmt.duration(minutes: p.minutes)).font(.readout(16, .regular)).foregroundStyle(Ink.muted)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(verbatim: Fmt.number(p.liters, 1)).font(.readout(17))
                Text("unit_l").font(.system(size: 13)).foregroundStyle(Ink.muted)
            }
            .frame(width: 66, alignment: .trailing)
        }
    }

    private var chart: some View {
        let profile = fuel.profile
        let color = fuel.isLow ? Ink.warning : Ink.ok
        return Chart {
            ForEach(profile.indices, id: \.self) { i in
                LineMark(x: .value("t", profile[i].minute), y: .value("l", profile[i].liters))
                    .lineStyle(StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(Ink.text)
            }
            RectangleMark(yStart: .value("a", 0), yEnd: .value("b", fuel.reserve))
                .foregroundStyle(Ink.warning.opacity(0.16))
            RuleMark(y: .value("r", fuel.reserve))
                .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 5]))
                .foregroundStyle(Ink.warning)
                .annotation(position: .bottom, alignment: .leading) {
                    Text("fuel_reserve_line \(Fmt.number(fuel.reserve))").font(.system(size: 14, weight: .semibold))
                }
            PointMark(x: .value("t", SampleFlight.totalMinutes), y: .value("l", fuel.landing))
                .symbolSize(140).foregroundStyle(color)
                .annotation(position: fuel.isLow ? .bottom : .top, alignment: .trailing) {
                    Text("fuel_landing_point \(Fmt.number(fuel.landing, 1))").font(.system(size: 15, weight: .bold)).foregroundStyle(color)
                }
        }
        .chartXScale(domain: 0...40)
        .chartYScale(domain: 0...max(40, fuel.block))
        .chartXAxis {
            AxisMarks(values: [0, 10, 20, 30]) { v in
                AxisGridLine().foregroundStyle(Ink.line)
                AxisValueLabel(anchor: .topLeading) {
                    Text(verbatim: Fmt.utc(SampleFlight.at(minute: v.as(Double.self) ?? 0))).font(.readout(13, .regular)).foregroundStyle(Ink.muted)
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                AxisGridLine().foregroundStyle(Ink.line)
                AxisValueLabel {
                    Text(verbatim: Fmt.number(v.as(Double.self) ?? 0) + " L").font(.readout(13, .regular)).foregroundStyle(Ink.muted)
                }
            }
        }
    }
}
