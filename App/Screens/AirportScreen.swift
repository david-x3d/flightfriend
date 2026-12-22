import FlightCore
import SwiftUI

/// Everything about one airport, one topic per page.
struct AirportScreen: View {
    enum Page: String, CaseIterable { case runways, weather, info, charts, notam }
    @Environment(AppModel.self) private var model
    let waypoint: Waypoint
    @State var page = Page.runways
    var onAction: () -> Void = {}

    private var pages: [Page] { Page.allCases.filter { $0 != .notam || model.notams.hasLogin || !model.notams.isSetupHidden } }

    var body: some View {
        let airport = model.airport(waypoint)
        CardPage {
            Card {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: waypoint.name).font(.title2.weight(.bold))
                    if let e = waypoint.elevationFt { Text(verbatim: "ELEV " + Fmt.altitude(e)).foregroundStyle(Ink.muted).monospacedDigit() }
                }
                WaypointActions(waypoint: waypoint, onAction: onAction)
            }
            if let airport { notices(airport) }
            PageBar(pages: pages, title: { L("airportpage_\($0.rawValue)") }, page: $page)
            switch page {
            case .runways: RunwayCard(waypoint: waypoint)
            case .weather: weather
            case .info: info(airport)
            case .charts: ChartsCard(airport: waypoint.ident)
            case .notam: notams
            }
        }
        .navigationTitle(Text(verbatim: waypoint.ident)).navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.refreshBriefing([waypoint]) }
        .onAppear { if Demo.isOn, let p = UserDefaults.standard.string(forKey: "airportpage").flatMap(Page.init(rawValue:)) { page = p } }
        .task { if model.weather.report(for: waypoint.ident) == nil || (model.notams.hasLogin && model.notams.entries[waypoint.ident] == nil) { await model.refreshBriefing([waypoint]) } }
    }

    @ViewBuilder private func notices(_ a: Airport) -> some View {
        let list = AirportNotice.notices(for: a, fuelGrade: model.currentAircraft?.fuel.grade)
        if !list.isEmpty {
            Card(title: "airport_notices", symbol: "exclamationmark.triangle", highlight: list.contains(where: \.isCritical) ? Ink.warning : Ink.caution) {
                ForEach(list, id: \.self) { Notice(text: $0.title, symbol: $0.symbol, color: $0.isCritical ? Ink.warning : Ink.caution) }
            }
        }
    }

    @ViewBuilder private var weather: some View {
        if let r = model.weather.report(for: waypoint.ident) {
            CardGrid(minimum: 380) {
                if let raw = r.metar, let m = r.decoded {
                    ReportCard(title: "METAR", category: m.category, issued: r.metarTime, limit: 90) {
                        if r.station != waypoint.ident { Notice(text: L("wx_nearest", r.station), symbol: "mappin.and.ellipse", color: Ink.caution) }
                        Text(verbatim: raw).font(.callout.monospaced()).textSelection(.enabled)
                        VStack(spacing: 0) {
                            ForEach(decoded(m), id: \.0) { name, value in
                                Divider()
                                ValueRow(name: name, value: value).multilineTextAlignment(.trailing).frame(minHeight: 44)
                            }
                        }
                    }
                }
                ReportCard(title: "TAF", issued: r.tafTime, limit: 720) {
                    if let taf = r.taf {
                        ForEach(Array(Self.breakTaf(taf).split(separator: "\n").enumerated()), id: \.offset) { i, line in
                            if i > 0 { Divider() }
                            Text(verbatim: String(line)).font(.callout.monospaced()).textSelection(.enabled)
                        }
                    } else { Text("wx_no_taf").foregroundStyle(Ink.muted) }
                }
            }
        } else {
            Card { if model.weather.isLoading { ProgressView().frame(maxWidth: .infinity) } else { Text("wx_none").foregroundStyle(Ink.muted) } }
        }
    }

    /// Only what the station reports.
    private func decoded(_ m: Metar) -> [(String, String)] {
        let temperature = Units.now.temperature
        func degrees(_ v: Double) -> String { Fmt.number(temperature.show(v)) + " " + temperature.rawValue }
        let rows: [(String, String?)] = [
            (L("unit_wind"), m.windText), (L("unit_visibility"), m.isCavok ? "CAVOK" : m.visibilityText), (L("wx_phenomena"), m.weather.isEmpty ? nil : m.weather.joined(separator: " ")),
            (L("wx_clouds"), m.isCavok ? nil : m.cloudText?.replacingOccurrences(of: ", ", with: "\n")), ("QNH", m.qnhHpa.map { Fmt.pressure($0) }),
            (L("unit_temperature"), m.temperature.map(degrees)), (L("wx_dewpoint"), m.dewPoint.map(degrees)),
        ]
        return rows.compactMap { name, value in value.map { (name, $0) } }
    }

    /// One change group per line.
    static func breakTaf(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s+(?=(PROB\d\d TEMPO|BECMG|FM\d{6})\b)"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"(?<!PROB\d\d)\s+(?=(TEMPO|PROB\d\d)\b)"#, with: "\n", options: .regularExpression)
    }

    @ViewBuilder private var notams: some View {
        if !model.notams.hasLogin { NotamSetup() } else { Card {
            Text(verbatim: "NOTAM").font(.headline)
            if let entry = model.notams.entries[waypoint.ident] {
                let window = model.briefingWindow, list = model.notams.notams(waypoint.ident, from: window.from, to: window.to)
                HStack {
                    Text(verbatim: list.isEmpty ? L("notam_none") : L("notam_count", "\(list.count)"))
                    Spacer()
                    AgeLabel(date: entry.updated, limit: 720)
                }
                ForEach(list) { n in Divider(); NotamRow(notam: n) }
            } else if model.notams.isLoading { ProgressView() } else { Text("notam_not_loaded").foregroundStyle(.secondary) }
        } }
    }

    @ViewBuilder private func info(_ airport: Airport?) -> some View {
        if let a = airport {
            CardGrid(minimum: 380) {
                if !a.frequencies.isEmpty {
                    Card(title: "airport_frequencies", symbol: "antenna.radiowaves.left.and.right") {
                        ForEach(a.frequencies, id: \.self) { f in
                            LabeledContent { Text(verbatim: f.value).font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(Ink.text).textSelection(.enabled) } label: { Text(verbatim: f.name ?? "") }
                        }
                    }
                }
                Card(title: "airport_fuel", symbol: "fuelpump") {
                    Text(verbatim: a.fuels.isEmpty ? L("notice_no_fuel") : a.fuels.map(\.label).joined(separator: ", ")).font(.headline).foregroundStyle(a.fuels.isEmpty ? Ink.caution : Ink.text)
                }
            }
            if let d = model.downloads.countries.first(where: { $0.airports.contains { $0.id == a.id } })?.updated {
                Text(verbatim: L("airport_data_from") + " " + Fmt.day(d) + " · openAIP").font(.footnote).foregroundStyle(Ink.muted)
            }
        } else { LinkCard(text: L("airport_no_details"), symbol: "arrow.down.circle") { DownloadsScreen() } }
    }
}

/// Original report first, decoded values below it.
private struct ReportCard<Content: View>: View {
    let title: String
    var category: FlightCategory?
    let issued: Date?
    let limit: Double
    @ViewBuilder let content: Content
    var body: some View {
        Card {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(verbatim: title).font(.title3.weight(.bold))
                if let category { Text(verbatim: category.rawValue).font(.headline).foregroundStyle(category.color) }
                Spacer()
                if let issued { AgeLabel(date: issued, limit: limit) }
            }
            content
        }
    }
}

/// All runways with size, surface and lights, and below each one its two directions with the present wind.
private struct RunwayCard: View {
    @Environment(AppModel.self) private var model
    let waypoint: Waypoint

    var body: some View {
        let data = model.runways(waypoint), strips = RunwayStrip.strips(data.list), report = model.weather.report(for: waypoint.ident)
        Card {
            if strips.isEmpty { Text("rwy_none").foregroundStyle(Ink.muted) }
            ForEach(Array(strips.enumerated()), id: \.offset) { i, s in
                if i > 0 { Divider().padding(.vertical, 4) }
                strip(s, report?.decoded)
            }
        }
        if !strips.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                if let report, report.decoded?.windSpeed != nil { Text(verbatim: L("rwy_wind_source", report.station)) }
                Text(verbatim: L("rwy_source", data.source))
            }.font(.footnote).foregroundStyle(Ink.muted).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6)
        }
    }

    private func strip(_ s: RunwayStrip, _ metar: Metar?) -> some View {
        let main = s.ends[0], isClosed = s.ends.allSatisfy(\.isClosed)
        let facts = [Self.surface(main.surface), s.ends.contains { $0.isLighted == true } ? L("rwy_lighted") : nil, main.pcn.map { "PCN " + $0 }].compactMap { $0 }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: s.name).font(.title2.weight(.bold)).monospacedDigit()
                Spacer()
                if let l = s.ends.compactMap(\.lengthM).max() { Text(verbatim: length(l, main.widthM)).font(.title3.weight(.semibold)).monospacedDigit() }
            }
            HStack(spacing: 6) {
                if isClosed { Text("notice_closed").foregroundStyle(Ink.warning).fontWeight(.semibold) }
                Text(verbatim: facts.joined(separator: " · ")).foregroundStyle(Ink.muted)
            }.font(.subheadline)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 20, verticalSpacing: 10) {
                ForEach(s.ends, id: \.self) { end($0, metar) }
            }
        }
    }

    private func end(_ r: Runway, _ metar: Metar?) -> some View {
        GridRow {
            Text(verbatim: r.designator).font(.headline).monospacedDigit().foregroundStyle(r.isClosed ? Ink.warning : Ink.text)
            Text(verbatim: magnetic(r)).monospacedDigit().foregroundStyle(Ink.muted)
            // METAR wind and runway heading are both true.
            if !r.isClosed, let h = r.trueHeading, let m = metar, !m.windVariable, let from = m.windDirection, let speed = m.windSpeed, speed >= 0.5 {
                let w = Wind.components(heading: h, windFrom: from, windSpeed: speed)
                Text(verbatim: (w.head >= 0 ? "HW " : "TW ") + Fmt.wind(abs(w.head))).fontWeight(.semibold).monospacedDigit().foregroundStyle(w.head >= -0.5 ? Ink.ok : Ink.caution)
                Text(verbatim: "XW " + Fmt.wind(abs(w.cross)) + (abs(w.cross) < 0.5 ? "" : w.cross > 0 ? " R" : " L")).monospacedDigit()
            }
            Text(verbatim: details(r)).font(.subheadline).foregroundStyle(Ink.muted).multilineTextAlignment(.trailing).frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func magnetic(_ r: Runway) -> String {
        guard let h = r.trueHeading else { return "–" }
        return Fmt.course(Geo.normalize(h - MagneticModel.declination(at: waypoint.coordinate, date: model.now))) + " M"
    }

    private func details(_ r: Runway) -> String {
        let s = Units.now.runway.scale
        return [r.approachAid, r.hasPapi == true ? "PAPI" : nil, r.toraM.map { "TORA " + Fmt.inUnit($0, s) }, r.ldaM.map { "LDA " + Fmt.inUnit($0, s) },
                r.displacedM.map { L("rwy_displaced", Fmt.inUnit($0, s)) }].compactMap { $0 }.joined(separator: " · ")
    }

    private func length(_ l: Double, _ width: Double?) -> String {
        let s = Units.now.runway.scale
        return Fmt.number(s.show(l)) + (width.map { " × " + Fmt.number(s.show($0)) } ?? "") + " " + s.symbol
    }

    /// openAIP surface codes.
    private static func surface(_ code: Int?) -> String {
        switch code {
        case 0, 5: L("surface_asphalt")
        case 1: L("surface_concrete")
        case 2: L("surface_grass")
        case 3: L("surface_sand")
        case 4: L("surface_water")
        case 7: L("surface_macadam")
        case 8: L("surface_stone")
        case 9: L("surface_coral")
        case 10, 11: L("surface_clay")
        case 12: L("surface_gravel")
        case 13: L("surface_earth")
        case 14: L("surface_ice")
        case 15: L("surface_snow")
        case 17, 18, 19: L("surface_metal")
        case 20: L("surface_wood")
        case nil, 22: L("surface_unknown")
        default: L("surface_other")
        }
    }
}

private struct NotamRow: View {
    let notam: Notam
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label { Text(verbatim: notam.category.title) } icon: { Image(systemName: notam.category.symbol) }
                    .font(.headline).foregroundStyle(notam.category.isCritical ? Ink.warning : Ink.text)
                Spacer()
                Text(verbatim: notam.id).font(.subheadline).foregroundStyle(.secondary)
            }
            Text(verbatim: notam.text).font(.callout.monospaced()).textSelection(.enabled)
            Text(verbatim: stamp(notam.start) + " – " + (notam.end.map { stamp($0) + (notam.isEstimated ? " EST" : "") } ?? "PERM"))
                .font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
            if let s = notam.schedule, !s.isEmpty { Text(verbatim: s).font(.subheadline).foregroundStyle(.secondary) }
        }.padding(.vertical, 4)
    }
    private func stamp(_ d: Date) -> String { Fmt.day(d) + " " + Fmt.utc(d) }
}
