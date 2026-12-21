import Charts
import SwiftUI

struct LogScreen: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var minute = 29.0
    @State private var playing = false
    @State private var speed = 10.0
    private let clock = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    private var now: SampleFlight.LogPoint { SampleFlight.logPoint(minute) }
    private var ship: SampleFlight.Aircraft {
        let leg = SampleFlight.legs.first { minute <= $0.endMinute } ?? SampleFlight.legs[2]
        return .init(x: now.x, y: now.y, trueTrack: leg.trueCourse, groundSpeed: now.groundSpeed, altitude: now.altitude)
    }

    var body: some View {
        VStack(spacing: 12) {
            if sizeClass == .regular {
                HStack(spacing: 12) {
                    map
                    summary.frame(width: 300)
                }
            } else {
                map
            }
            charts
            controls
        }
        .padding(12).padding(.bottom, 10)
        .onReceive(clock) { _ in
            guard playing else { return }
            minute = min(SampleFlight.totalMinutes, minute + speed * 0.1 / 60)
            if minute >= SampleFlight.totalMinutes { playing = false }
        }
    }

    private var map: some View {
        MapCanvas(projection: MapProjection(scale: sizeClass == .regular ? 5.0 : 4.0, rotation: 0,
                                            anchor: CGPoint(x: 0.5, y: 0.5), center: CGPoint(x: 29, y: -21)),
                  ship: ship, showsAirspaces: false, activeLeg: nil, track: SampleFlight.log)
            .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var summary: some View {
        Panel(title: "log_title") {
            Row(label: "log_date", value: Fmt.day(SampleFlight.departure))
            Row(label: "plan_aircraft", value: SampleFlight.registration)
            Row(label: "log_takeoff", value: Fmt.utc(SampleFlight.departure))
            Row(label: "log_landing", value: Fmt.utc(SampleFlight.eta))
            Row(label: "log_time", value: Fmt.duration(minutes: SampleFlight.totalMinutes))
            Row(label: "plan_distance", value: Fmt.number(SampleFlight.totalNM, 1), unit: "unit_nm")
            Row(label: "log_max_alt", value: Fmt.number(SampleFlight.log.map(\.altitude).max() ?? 0), unit: "unit_ft")
            Spacer(minLength: 0)
        }
    }

    private var charts: some View {
        VStack(alignment: .leading, spacing: 6) {
            header("log_altitude", Fmt.number(now.altitude), "unit_ft")
            altitudeChart.frame(height: 130)
            Spacer().frame(height: 6)
            header("ab_gs", Fmt.number(now.groundSpeed), "unit_kt")
            speedChart.frame(height: 82)
        }
        .padding(14)
        .background(Ink.panel, in: RoundedRectangle(cornerRadius: 14))
    }

    private func header(_ title: LocalizedStringKey, _ value: String, _ unit: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Ink.muted)
            Text(verbatim: value).font(.readout(20))
            Text(unit).font(.system(size: 14)).foregroundStyle(Ink.muted)
        }
    }

    private var altitudeChart: some View {
        Chart {
            ForEach(SampleFlight.log) { p in
                AreaMark(x: .value("t", p.minute), y: .value("ft", p.terrain), series: .value("s", "terrain"))
                    .foregroundStyle(Color(hex: 0x5B5140))
            }
            ForEach(SampleFlight.log) { p in
                LineMark(x: .value("t", p.minute), y: .value("ft", p.altitude), series: .value("s", "altitude"))
                    .lineStyle(StrokeStyle(lineWidth: 3)).foregroundStyle(Ink.ok)
            }
            RuleMark(x: .value("t", minute)).lineStyle(StrokeStyle(lineWidth: 2)).foregroundStyle(Ink.text)
            PointMark(x: .value("t", minute), y: .value("ft", now.altitude)).symbolSize(110).foregroundStyle(Ink.text)
        }
        .chartYScale(domain: 0...4000)
        .chartXScale(domain: 0...SampleFlight.totalMinutes)
        .chartXAxis(.hidden)
        .chartYAxis { yAxis([0, 2000, 4000]) }
    }

    private var speedChart: some View {
        Chart {
            ForEach(SampleFlight.log) { p in
                LineMark(x: .value("t", p.minute), y: .value("kt", p.groundSpeed))
                    .lineStyle(StrokeStyle(lineWidth: 3)).foregroundStyle(Ink.airspace)
            }
            RuleMark(x: .value("t", minute)).lineStyle(StrokeStyle(lineWidth: 2)).foregroundStyle(Ink.text)
            PointMark(x: .value("t", minute), y: .value("kt", now.groundSpeed)).symbolSize(110).foregroundStyle(Ink.text)
        }
        .chartYScale(domain: 0...150)
        .chartXScale(domain: 0...SampleFlight.totalMinutes)
        .chartXAxis {
            AxisMarks(values: [0, 10, 20, 30]) { v in
                AxisGridLine().foregroundStyle(Ink.line)
                AxisValueLabel(anchor: .topLeading) {
                    Text(verbatim: Fmt.utc(SampleFlight.at(minute: v.as(Double.self) ?? 0)))
                        .font(.readout(13, .regular)).foregroundStyle(Ink.muted)
                }
            }
        }
        .chartYAxis { yAxis([0, 75, 150]) }
    }

    private func yAxis(_ values: [Double]) -> some AxisContent {
        AxisMarks(position: .leading, values: values) { v in
            AxisGridLine().foregroundStyle(Ink.line)
            AxisValueLabel {
                Text(verbatim: Fmt.number(v.as(Double.self) ?? 0)).font(.readout(13, .regular)).foregroundStyle(Ink.muted)
                    .frame(width: 40, alignment: .trailing)
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 14) {
            Button {
                if minute >= SampleFlight.totalMinutes { minute = 0 }
                playing.toggle()
            } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Ink.bg).frame(width: 76, height: 54)
                    .background(Ink.touch, in: RoundedRectangle(cornerRadius: 12))
            }
            .accessibilityLabel(Text(playing ? "log_pause" : "log_play"))
            Text(verbatim: Fmt.utc(SampleFlight.at(minute: minute))).font(.readout(22)).frame(width: 84)
            Slider(value: $minute, in: 0...SampleFlight.totalMinutes)
            ForEach([1.0, 10, 60], id: \.self) { s in
                Button { speed = s } label: {
                    Text(verbatim: Fmt.number(s) + "×").font(.readout(17))
                        .foregroundStyle(speed == s ? Ink.bg : Ink.touch)
                        .frame(width: 56, height: 54)
                        .background(speed == s ? Ink.touch : Ink.raised, in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
        .buttonStyle(.plain)
    }
}
