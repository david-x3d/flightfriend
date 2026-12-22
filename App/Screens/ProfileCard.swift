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
        Card(title: "plan_profile", symbol: "mountain.2") {
            Chart {
                ForEach(points.filter { $0.ground != nil }) { p in
                    AreaMark(x: .value("NM", p.distance), y: .value("ft", max(0, p.ground ?? 0)))
                        .foregroundStyle(LinearGradient(colors: [Color(hex: 0x8A7A5C), Color(hex: 0x3A3428)], startPoint: .top, endPoint: .bottom))
                }
                ForEach(points) { p in
                    LineMark(x: .value("NM", p.distance), y: .value("ft", p.altitude)).foregroundStyle(Ink.route).lineStyle(StrokeStyle(lineWidth: 3))
                }
            }
            .chartXScale(domain: 0...max(1, result.distance))
            .chartXAxis { AxisMarks(preset: .aligned) { v in AxisGridLine(); AxisValueLabel { if let d = v.as(Double.self) { Text(verbatim: Fmt.number(d) + " NM") } } } }
            .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let a = v.as(Double.self) { Text(verbatim: Fmt.number(a) + " ft") } } } }
            .frame(height: 170)
            if let low { Notice(text: L("plan_profile_low", Fmt.number(low)), symbol: "exclamationmark.triangle.fill", color: Ink.caution).font(.subheadline) }
            if points.contains(where: { $0.ground == nil }) {
                if isLoading { ProgressView() } else { Notice(text: L("plan_profile_gap"), symbol: "wifi.exclamationmark", color: Ink.caution).font(.subheadline) }
            }
        }
        .task(id: result) { await load() }
    }

    /// First point with less than 1000 ft of clearance, away from departure and destination.
    private var low: Double? {
        points.first { p in p.distance > 5 && p.distance < result.distance - 5 && (p.ground.map { p.altitude - $0 < 1000 } ?? false) }?.distance
    }

    private func load() async {
        isLoading = true
        let flight = FlightSimulator(plan: model.plan, result: result), start = Date(), steps = 160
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
