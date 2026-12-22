import Charts
import CoreTransferable
import FlightCore
import SwiftUI
import UniformTypeIdentifiers

struct LogList: View {
    @Environment(AppModel.self) private var model
    @State private var isShowingDemo = false
    var body: some View {
        CardPage {
            if model.recording != nil, model.simulator == nil {
                Card(highlight: Ink.warning) { HStack { Notice(text: L("log_recording"), symbol: "record.circle", color: Ink.warning); Spacer(); Button("log_stop") { model.stopRecording() }.glassButton() } }
            }
            CardGrid {
                ForEach(model.logs) { log in
                    NavigationLink { LogDetail(log: log) } label: { LogCard(log: log) }
                        .buttonStyle(PressableStyle()).accessibilityIdentifier("log-card")
                        .overlay(alignment: .topTrailing) {
                            Menu { Button("common_delete", systemImage: "trash", role: .destructive) { model.deleteLogs([log.id]) } }
                                label: { Image(systemName: "ellipsis").frame(width: 48, height: 48).contentShape(.rect) }.padding(6).accessibilityLabel(Text("ac_more"))
                        }
                }
            }
        }
        .overlay { if model.logs.isEmpty && model.recording == nil { ContentUnavailableView("log_empty", systemImage: "chart.xyaxis.line", description: Text("log_empty_detail")) } }
        .navigationTitle("more_logs").navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $isShowingDemo) { if let log = model.logs.first { LogDetail(log: log) } }
        .task { if Demo.sheet == "log" { isShowingDemo = true } }
    }
}

private struct LogCard: View {
    let log: TrackLog
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: log.title.isEmpty ? log.aircraft : log.title).font(.title3.weight(.bold)).lineLimit(1).padding(.trailing, 40)
                Text(verbatim: [log.start.map(Fmt.day), log.aircraft].compactMap { $0 }.joined(separator: " · ")).font(.subheadline).foregroundStyle(Ink.muted)
                if let n = log.routeChanges?.count, n > 0 { Label { Text(verbatim: L("route_changes_count", "\(n)")) } icon: { Image(systemName: "arrow.triangle.swap") }.font(.subheadline).foregroundStyle(Ink.muted) }
            }
            TrackShape(points: log.points).stroke(Ink.route, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)).frame(height: 90).padding(.vertical, 6).accessibilityHidden(true)
            HStack {
                Stat(label: "TIME", value: Fmt.duration(minutes: log.duration / 60) + " h")
                Stat(label: "DIST", value: Fmt.dist(log.distance))
                Stat(label: "MAX ALT", value: log.maxAltitudeFt.map { Fmt.altitude($0) } ?? "–")
            }
        }
    }
}

/// Outline of the flown track, scaled to fit.
private struct TrackShape: Shape {
    let points: [Fix]
    func path(in rect: CGRect) -> Path {
        guard points.count > 1, let first = points.first?.coordinate else { return Path() }
        let step = max(1, points.count / 200), scale = cos(first.latitude * .pi / 180)
        let xy = stride(from: 0, to: points.count, by: step).map { CGPoint(x: Geo.difference(points[$0].coordinate.longitude, first.longitude) * scale, y: -points[$0].coordinate.latitude) }
        let minX = xy.map(\.x).min()!, maxX = xy.map(\.x).max()!, minY = xy.map(\.y).min()!, maxY = xy.map(\.y).max()!
        let k = min(rect.width / max(maxX - minX, 1e-4), rect.height / max(maxY - minY, 1e-4))
        var p = Path()
        p.addLines(xy.map { CGPoint(x: rect.midX + ($0.x - (minX + maxX) / 2) * k, y: rect.midY + ($0.y - (minY + maxY) / 2) * k) })
        return p
    }
}

private struct GPXFile: Transferable {
    let log: TrackLog
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: UTType(filenameExtension: "gpx") ?? .xml) { Data($0.log.gpx.utf8) }
            .suggestedFileName { ($0.log.title.isEmpty ? "track" : $0.log.title) + ".gpx" }
    }
}

struct LogDetail: View {
    let log: TrackLog
    @State private var seconds = 0.0
    @State private var isPlaying = false
    @State private var samples: [Fix] = []
    @State private var isShowingChanges = false
    private let clock = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    private var time: Date { (log.start ?? Date()).addingTimeInterval(seconds) }

    var body: some View {
        let fix = log.fix(at: time), altitude = Units.now.altitude.scale, speed = Units.now.speed.scale
        VStack(spacing: 0) {
            MapView(isFollowing: .constant(false), onSelect: { _ in }, insets: .zero, recordedTrack: log.points, recordedPosition: fix)
                .frame(minHeight: 200)
            VStack(spacing: 12) {
                HStack {
                    value("UTC", Fmt.utc(time))
                    value("GS", fix?.groundSpeed.map { Fmt.speed($0) } ?? "–")
                    value("ALT", fix.map { Fmt.altitude($0.altitudeFt) } ?? "–")
                    value("MAX ALT", log.maxAltitudeFt.map { Fmt.altitude($0) } ?? "–")
                }
                chart("ALT " + altitude.symbol, Ink.data) { altitude.show($0.altitudeFt) }.frame(height: 120)
                chart("GS " + speed.symbol, Ink.ok) { speed.show($0.groundSpeed ?? 0) }.frame(height: 90)
                HStack(spacing: 14) {
                    Button { if seconds >= log.duration { seconds = 0 }; isPlaying.toggle() } label: {
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill").font(.title2).frame(width: 48, height: 48)
                    }.accessibilityLabel(Text(isPlaying ? "log_pause" : "log_play"))
                    Slider(value: $seconds, in: 0...max(1, log.duration)).accessibilityLabel(Text("log_position"))
                }
            }
            .padding(16).glass(.rect(cornerRadius: 24)).padding(12)
        }
        .background { Backdrop() }
        .navigationTitle(Text(verbatim: log.title)).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if log.routeChanges?.isEmpty == false { Button("route_changes", systemImage: "arrow.triangle.swap") { isShowingChanges = true } }
            ShareLink(item: GPXFile(log: log), preview: SharePreview(log.title))
        }
        .sheet(isPresented: $isShowingChanges) { RouteChangeList(changes: log.routeChanges ?? []).glassSheet() }
        .onAppear {
            let step = max(1, log.points.count / 400)
            samples = stride(from: 0, to: log.points.count, by: step).map { log.points[$0] }
            if Demo.isOn { seconds = log.duration * 0.45 }
        }
        .onReceive(clock) { _ in
            guard isPlaying else { return }
            seconds = min(log.duration, seconds + 3) // 30 times real speed
            if seconds >= log.duration { isPlaying = false }
        }
    }

    private func value(_ label: String, _ value: String) -> some View {
        VStack(spacing: 1) {
            Text(verbatim: label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(verbatim: value).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }.frame(maxWidth: .infinity)
    }

    private func chart(_ label: String, _ color: Color, _ get: @escaping (Fix) -> Double) -> some View {
        Chart {
            ForEach(samples, id: \.time) { LineMark(x: .value("UTC", $0.time), y: .value(label, get($0))).foregroundStyle(color) }
            RuleMark(x: .value("UTC", time)).foregroundStyle(Ink.text)
        }
        .chartXAxis { AxisMarks(preset: .aligned, values: .automatic(desiredCount: 4)) { v in AxisGridLine(); AxisValueLabel { if let d = v.as(Date.self) { Text(verbatim: Fmt.utc(d)) } } } }
        // Equal label widths keep both charts aligned.
        .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let n = v.as(Double.self) { Text(verbatim: Fmt.number(n)).frame(width: 48, alignment: .leading) } } } }
        .chartYAxisLabel { Text(verbatim: label) }
        .transaction { $0.animation = nil }
    }
}
