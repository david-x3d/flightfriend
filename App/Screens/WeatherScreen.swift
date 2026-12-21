import SwiftUI

struct WeatherScreen: View {
    private struct Station: Identifiable {
        let ident: String, name: String, category: String, color: Color
        let metar: String, metarAge: Int, taf: String, tafAge: Int
        let wind: String, visibility: String, ceiling: String, temperature: String, qnh: Double
        var id: String { ident }
    }

    private let stations = [
        Station(ident: "XNOR", name: "Nordau", category: "VFR", color: Ink.ok,
                metar: "METAR XNOR 210920Z 23010KT 9999 SCT038 05/01 Q1019", metarAge: 25,
                taf: "TAF XNOR 210500Z 2106/2115 23010KT 9999 SCT035 BECMG 2110/2112 25014KT", tafAge: 285,
                wind: "230° / 10", visibility: "≥ 10", ceiling: "—", temperature: "5 / 1", qnh: 1019),
        Station(ident: "XSEE", name: "Seeheim", category: "MVFR", color: Ink.caution,
                metar: "METAR XSEE 210820Z 24012KT 6000 -RA BKN024 04/02 Q1018", metarAge: 85,
                taf: "TAF XSEE 210500Z 2106/2115 24012KT 6000 -RA BKN024 BECMG 2109/2111 9999 NSW BKN040", tafAge: 285,
                wind: "240° / 12", visibility: "6", ceiling: Fmt.number(2400), temperature: "4 / 2", qnh: 1018),
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack {
                    Text("wx_updated \(Fmt.utc(SampleFlight.at(minute: -20)))").font(.system(size: 16)).foregroundStyle(Ink.muted)
                    Spacer()
                    TouchButton(title: "wx_refresh", symbol: "arrow.clockwise", fills: false)
                }
                ForEach(stations) { card($0) }
            }
            .padding(16)
        }
    }

    private func card(_ s: Station) -> some View {
        Panel {
            HStack(alignment: .center, spacing: 12) {
                Text(verbatim: s.ident).font(.system(size: 24, weight: .bold))
                Text(verbatim: s.name).font(.system(size: 18)).foregroundStyle(Ink.muted)
                Spacer()
                Text(verbatim: s.category).font(.system(size: 17, weight: .heavy)).foregroundStyle(Ink.bg)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(s.color, in: RoundedRectangle(cornerRadius: 7))
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), alignment: .leading)], alignment: .leading, spacing: 10) {
                Readout(label: "wx_wind", value: s.wind, unit: "unit_kt", size: 24)
                Readout(label: "wx_visibility", value: s.visibility, unit: "unit_km", size: 24)
                Readout(label: "wx_ceiling", value: s.ceiling, unit: s.ceiling == "—" ? nil : "unit_ft", size: 24)
                Readout(label: "wx_temperature", value: s.temperature, unit: "unit_c", size: 24)
                Readout(label: "ab_qnh", value: String(format: "%.0f", s.qnh), unit: "unit_hpa", size: 24)
            }
            Divider().overlay(Ink.line)
            raw("ab_metar", s.metar, age: s.metarAge, limit: 60)
            raw("ab_taf", s.taf, age: s.tafAge, limit: 360)
        }
    }

    private func raw(_ title: LocalizedStringKey, _ text: String, age: Int, limit: Int) -> some View {
        let old = age > limit
        return HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 15, weight: .bold))
                HStack(spacing: 5) {
                    Image(systemName: old ? "exclamationmark.triangle.fill" : "clock")
                    Text("wx_age \(Fmt.duration(minutes: Double(age)))")
                }
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(old ? Ink.caution : Ink.muted)
                .fixedSize()
            }
            .frame(width: 130, alignment: .leading)
            Text(verbatim: text).font(.system(size: 16, design: .monospaced)).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}
