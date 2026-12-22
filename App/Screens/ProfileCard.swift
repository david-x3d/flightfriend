import Charts
import FlightCore
import SwiftUI

/// Planned altitude over the real terrain below the route.
struct ProfileCard: View {
    @Environment(AppModel.self) private var model
    let result: PlanResult
    @State private var points: [Point] = []
    @State private var isLoading = true
    struct Point: Identifiable { let id: Int; let distance: Double; let coordinate: Coordinate; let altitude: Double; var ground: Double? }

    /// Long routes would need hundreds of elevation tiles.
    static func isUseful(_ r: PlanResult) -> Bool { r.distance > 1 && r.distance <= 500 }

    var body: some View {
        let along = Units.now.distance.scale, height = Units.now.altitude.scale
        Card(title: "plan_profile", symbol: "mountain.2") {
            Chart {
                ForEach(points.filter { $0.ground != nil }) { p in
                    AreaMark(x: .value("Distance", along.show(p.distance)), y: .value("Altitude", height.show(max(0, p.ground ?? 0))))
                        .foregroundStyle(Color(hex: 0x6B5F49))
                }
                if let hit = clearance.impact {
                    RuleMark(x: .value("Distance", along.show(hit))).foregroundStyle(Ink.warning).lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 4]))
                }
                ForEach(points) { p in
                    LineMark(x: .value("Distance", along.show(p.distance)), y: .value("Altitude", height.show(p.altitude))).foregroundStyle(Ink.route).lineStyle(StrokeStyle(lineWidth: 3))
                }
            }
            .chartXScale(domain: 0...max(1, along.show(result.distance)))
            .chartXAxis { AxisMarks(preset: .aligned) { v in AxisGridLine(); AxisValueLabel { if let d = v.as(Double.self) { Text(verbatim: Fmt.number(d) + " " + along.symbol) } } } }
            .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let a = v.as(Double.self) { Text(verbatim: Fmt.number(a) + " " + height.symbol) } } } }
            .frame(height: 170)
            if let hit = clearance.impact { Notice(text: L("plan_profile_impact", Fmt.dist(hit)), symbol: "exclamationmark.octagon.fill", color: Ink.warning).font(.subheadline) }
            if let low = clearance.low, low < clearance.impact ?? .infinity { Notice(text: L("plan_profile_low", Fmt.altitude(1000), Fmt.dist(low)), symbol: "exclamationmark.triangle.fill", color: Ink.caution).font(.subheadline) }
            if points.contains(where: { $0.ground == nil }) {
                if isLoading { ProgressView() } else { Notice(text: L("plan_profile_gap"), symbol: "wifi.exclamationmark", color: Ink.caution).font(.subheadline) }
            }
        }
        .task(id: result) { await load() }
    }

    private var clearance: RouteClearance {
        RouteClearance(samples: points.map { .init(distance: $0.distance, altitudeFt: $0.altitude, groundFt: $0.ground) }, routeDistance: result.distance)
    }

    private func load() async {
        isLoading = true
        let flight = FlightSimulator(plan: model.plan, result: result), start = Date(), steps = min(600, max(160, Int(result.distance * 3)))
        var distance = 0.0, last: Coordinate?, new: [Point] = []
        for i in 0...steps {
            guard let f = flight.fix(at: flight.duration * Double(i) / Double(steps), start: start) else { continue }
            if let last { distance += Geo.distance(last, f.coordinate) }
            last = f.coordinate
            new.append(Point(id: i, distance: distance, coordinate: f.coordinate, altitude: f.altitudeFt))
        }
        // Asking for a height starts its download; ask again until all have arrived.
        for _ in 0..<60 {
            for i in new.indices where new[i].ground == nil { new[i].ground = model.terrain.elevationFt(new[i].coordinate) }
            points = new
            if !new.contains(where: { $0.ground == nil }) { break }
            try? await Task.sleep(for: .milliseconds(700))
            if Task.isCancelled { return }
        }
        isLoading = false
    }
}
