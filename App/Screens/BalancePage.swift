import Charts
import FlightCore
import SwiftUI

/// Loads per station with mass and centre of gravity for the whole flight.
struct BalancePage: View {
    @Environment(AppModel.self) private var model
    @State private var editing: Aircraft?

    var body: some View {
        Group {
            if let a = model.currentAircraft, let b = a.balance, b.isComplete { page(a, b) } else {
                ContentUnavailableView { Label("wb_empty", systemImage: "scalemass") } description: { Text("wb_empty_detail") } actions: {
                    Button("wb_enter") {
                        var a = model.currentAircraft ?? Aircraft()
                        if a.balance == nil { a.balance = WeightBalance() }
                        editing = a
                    }.glassButton(prominent: true)
                }.glassPage()
            }
        }
        .sheet(item: $editing) { AircraftEditor(aircraft: $0).glassSheet() }
    }

    private func page(_ a: Aircraft, _ b: WeightBalance) -> some View {
        let loads = b.stations.indices.map(load), takeoffFuel = max(0, model.plan.blockFuel - a.fuel.taxi)
        // Without a route the landing point is shown with empty tanks.
        let landingFuel = model.result.map { max(0, $0.landing) } ?? 0
        let r = b.compute(loads: loads, takeoffFuel: takeoffFuel, landingFuel: landingFuel, fuelUnit: a.fuel.unit)
        let mass = Units.now.massScale(b.massUnit)
        return CardPage {
            CardGrid(minimum: 380) {
                Card(title: "wb_loads", symbol: "person.2") {
                    ForEach(Array(b.stations.enumerated()), id: \.offset) { i, s in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(verbatim: s.name)
                                if s.maximum > 0 { Text(verbatim: "max " + Fmt.mass(s.maximum, b.massUnit)).font(.subheadline).foregroundStyle(load(i) > s.maximum ? Ink.warning : Ink.muted) }
                            }
                            Spacer()
                            TextField(value: binding(i).shown(in: mass, digits: 1), format: .number.precision(.fractionLength(0...1))) { Text(verbatim: s.name) }
                                .keyboardType(.decimalPad).multilineTextAlignment(.trailing).font(.title3.weight(.semibold)).monospacedDigit().frame(maxWidth: 110)
                            Text(verbatim: mass.symbol).foregroundStyle(Ink.muted)
                        }.frame(minHeight: 44)
                        Divider()
                    }
                    ValueRow(name: L("wb_takeoff_fuel"), value: Fmt.fuel(takeoffFuel, a.fuel.unit))
                    if model.plan.blockFuel == 0 { Notice(text: L("fuel_enter_block"), symbol: "info.circle", color: Ink.muted).font(.subheadline) }
                }
                Card(title: "wb_title", symbol: "scalemass", highlight: r.isPermitted ? nil : Ink.warning) {
                    chart(b, r).frame(height: 260)
                    ForEach(WeightBalance.Phase.allCases, id: \.self) { p in
                        if let point = r.points[p] {
                            HStack {
                                Text(verbatim: L("wbphase_\(p.rawValue)")).foregroundStyle(Ink.muted)
                                Spacer()
                                Text(verbatim: Fmt.mass(point.mass, b.massUnit) + "   " + Fmt.number(point.arm, armDigits(b)) + " " + b.armUnit.lowercased())
                                    .fontWeight(.semibold).monospacedDigit().foregroundStyle(point.isInside ? Ink.text : Ink.warning)
                            }
                        }
                    }
                    if r.isPermitted { Notice(text: L("wb_ok"), symbol: "checkmark.circle.fill", color: Ink.ok) }
                    ForEach(r.problems, id: \.self) { Notice(text: message($0, b.massUnit), symbol: "exclamationmark.triangle.fill", color: Ink.warning) }
                }
            }
        }
    }

    private func load(_ i: Int) -> Double { model.plan.loads.flatMap { $0.indices.contains(i) ? $0[i] : nil } ?? 0 }

    private func binding(_ i: Int) -> Binding<Double> {
        Binding(get: { load(i) }, set: { value in
            var list = model.plan.loads ?? []
            while list.count <= i { list.append(0) }
            list[i] = max(0, value)
            model.plan.loads = list
        })
    }

    private func armDigits(_ b: WeightBalance) -> Int { b.armUnit == "M" ? 3 : 1 }

    private func message(_ p: WeightBalance.Problem, _ unit: MassUnit) -> String {
        switch p {
        case .takeoffMass(let over): L("wb_over_takeoff", Fmt.excessMass(over, unit))
        case .landingMass(let over): L("wb_over_landing", Fmt.excessMass(over, unit))
        case .stationOver(let name, let over): L("wb_over_station", name, Fmt.excessMass(over, unit))
        case .balance(let phase): L("wb_outside", L("wbphase_\(phase.rawValue)"))
        case .balanceEnRoute: L("wb_outside_en_route")
        }
    }

    private func chart(_ b: WeightBalance, _ r: WeightBalance.Result) -> some View {
        let mass = Units.now.massScale(b.massUnit)
        let corners = b.envelope + b.envelope.prefix(1), path = [WeightBalance.Phase.takeoff, .landing, .zeroFuel].compactMap { r.points[$0] }
        let arms = b.envelope.map(\.arm) + path.map(\.arm), masses = (b.envelope.map(\.mass) + path.map(\.mass)).map(mass.show)
        let armPad = max(0.001, (arms.max()! - arms.min()!) * 0.08), massPad = max(1, (masses.max()! - masses.min()!) * 0.08)
        return Chart {
            ForEach(Array(corners.enumerated()), id: \.offset) { _, c in
                LineMark(x: .value("CG", c.arm), y: .value("Mass", mass.show(c.mass)), series: .value("Line", "envelope")).foregroundStyle(Ink.muted).lineStyle(StrokeStyle(lineWidth: 2))
            }
            ForEach(Array(path.enumerated()), id: \.offset) { _, p in
                LineMark(x: .value("CG", p.arm), y: .value("Mass", mass.show(p.mass)), series: .value("Line", "flight")).foregroundStyle(Ink.text).lineStyle(StrokeStyle(lineWidth: 2))
                PointMark(x: .value("CG", p.arm), y: .value("Mass", mass.show(p.mass))).foregroundStyle(p.isInside ? Ink.ok : Ink.warning).symbolSize(110)
            }
        }
        .chartXScale(domain: arms.min()! - armPad...arms.max()! + armPad).chartYScale(domain: masses.min()! - massPad...masses.max()! + massPad)
        .chartXAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel(anchor: .top, collisionResolution: .disabled) { if let d = v.as(Double.self) { Text(verbatim: Fmt.number(d, b.armUnit == "M" ? 2 : 0) + " " + b.armUnit.lowercased()) } } } }
        .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let d = v.as(Double.self) { Text(verbatim: Fmt.number(d) + " " + mass.symbol) } } } }
        .accessibilityLabel(Text("wb_title"))
    }
}
