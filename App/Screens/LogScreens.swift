import Charts
import CoreTransferable
import FlightCore
import SwiftUI
import UniformTypeIdentifiers

struct LogList: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        List {
            if model.recording != nil, model.simulator == nil {
                Section { HStack { Notice(text: L("log_recording"), symbol: "record.circle", color: Ink.warning); Spacer(); Button("log_stop") { model.stopRecording() }.buttonStyle(.bordered) } }
            }
            ForEach(model.logs) { log in
                NavigationLink { LogDetail(log: log) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: log.title.isEmpty ? log.aircraft : log.title).font(.headline)
                        Text(verbatim: [log.start.map(Fmt.day), log.aircraft, Fmt.duration(minutes: log.duration / 60) + " h", Fmt.distance(log.distance) + " NM"].compactMap { $0 }.joined(separator: " · "))
                            .font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                    }.frame(minHeight: 44)
                }
            }
            .onDelete { set in model.deleteLogs(Set(set.map { model.logs[$0].id })) }
        }
        .overlay { if model.logs.isEmpty && model.recording == nil { ContentUnavailableView("log_empty", systemImage: "chart.xyaxis.line", description: Text("log_empty_detail")) } }
        .readableWidth()
        .navigationTitle("more_logs").navigationBarTitleDisplayMode(.inline)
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
    private let clock = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    private var time: Date { (log.start ?? Date()).addingTimeInterval(seconds) }

    var body: some View {
        let fix = log.fix(at: time)
        VStack(spacing: 0) {
            MapView(isFollowing: .constant(false), onSelect: { _ in }, insets: .zero, recordedTrack: log.points, recordedPosition: fix)
                .frame(minHeight: 200)
            VStack(spacing: 12) {
                HStack {
                    value("UTC", Fmt.utc(time))
                    value("GS", fix?.groundSpeed.map { Fmt.number($0) + " kt" } ?? "–")
                    value("ALT", fix.map { Fmt.number($0.altitudeFt) + " ft" } ?? "–")
                    value("MAX ALT", log.maxAltitudeFt.map { Fmt.number($0) + " ft" } ?? "–")
                }
                chart("ALT ft", Ink.touch) { $0.altitudeFt }.frame(height: 120)
                chart("GS kt", Ink.ok) { $0.groundSpeed ?? 0 }.frame(height: 90)
                HStack(spacing: 14) {
                    Button { if seconds >= log.duration { seconds = 0 }; isPlaying.toggle() } label: {
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill").font(.title2).frame(width: 48, height: 48)
                    }.accessibilityLabel(Text(isPlaying ? "log_pause" : "log_play"))
                    Slider(value: $seconds, in: 0...max(1, log.duration)).accessibilityLabel(Text("log_position"))
                }
            }
            .padding(16).background(Ink.panel)
        }
        .navigationTitle(Text(verbatim: log.title)).navigationBarTitleDisplayMode(.inline)
        .toolbar { ShareLink(item: GPXFile(log: log), preview: SharePreview(log.title)) }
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
