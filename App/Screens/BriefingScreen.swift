import FlightCore
import SwiftUI

/// Weather, NOTAMs and airport notices for the route.
struct BriefingScreen: View {
    @Environment(AppModel.self) private var model
    @State private var extra: [Waypoint] = []
    @State private var isSearching = false
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        NavigationStack {
            CardPage {
                if let error = model.weather.error { Card { Notice(text: L("wx_failed", error), symbol: "wifi.exclamationmark", color: Ink.caution) } }
                if let error = model.notams.error { Card { Notice(text: L("notam_failed", error), symbol: "wifi.exclamationmark", color: Ink.caution) } }
                NotamSetup()
                if !model.briefingAirports.isEmpty { OfflineCard() }
                section("brief_route", model.briefingAirports)
                section("brief_other", extra)
            }
            .overlay {
                if model.briefingAirports.isEmpty && extra.isEmpty {
                    ContentUnavailableView { Label("brief_empty", systemImage: "cloud.sun") } description: { Text("brief_empty_detail") } actions: {
                        Button("map_search") { isSearching = true }.glassButton(prominent: true)
                    }
                }
            }
            .navigationTitle("tab_briefing").navigationBarTitleDisplayMode(UIDevice.current.userInterfaceIdiom == .pad ? .inline : .large)
            .toolbar {
                ToolbarItem(placement: .primaryAction) { Button("map_search", systemImage: "magnifyingglass") { isSearching = true } }
                ToolbarItem(placement: .primaryAction) {
                    if model.weather.isLoading || model.notams.isLoading { ProgressView() }
                    else { Button("common_refresh", systemImage: "arrow.clockwise") { Task { await model.refreshBriefing(extra) } } }
                }
            }
            .refreshable { await model.refreshBriefing(extra) }
            .task(id: model.briefingAirports.map(\.ident)) { await model.refreshBriefing(extra) }
            .sheet(isPresented: $isSearching) {
                WaypointSearch(title: "map_search") { w in
                    isSearching = false
                    guard w.kind == .airport, !(extra + model.briefingAirports).contains(where: { $0.ident == w.ident }) else { return }
                    extra.append(w)
                    Task { await model.refreshBriefing(extra) }
                }.glassSheet()
            }
        }
    }

    @ViewBuilder private func section(_ title: LocalizedStringKey, _ airports: [Waypoint]) -> some View {
        if !airports.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.title3.weight(.bold)).padding(.leading, 6).accessibilityAddTraits(.isHeader)
                Card {
                    if width != .compact { BriefingRow.header }
                    ForEach(airports) { a in
                        if a.id != airports.first?.id || width != .compact { Divider() }
                        NavigationLink { AirportScreen(waypoint: a) } label: { BriefingRow(waypoint: a, isWide: width != .compact) }
                            .buttonStyle(PressableStyle()).accessibilityIdentifier("airport-\(a.ident)")
                    }
                }
            }
        }
    }
}

/// Offers the NOTAM login until the user closes it.
private struct NotamSetup: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if !model.notams.hasLogin, !model.notams.isSetupHidden {
            LinkCard(text: L("notam_setup"), symbol: "person.badge.key", destination: { SettingsScreen() }, onClose: { withAnimation(.snappy) { model.notams.isSetupHidden = true } })
        }
    }
}

/// Card that leads to another page.
struct LinkCard<Destination: View>: View {
    let text: String
    let symbol: String
    @ViewBuilder let destination: () -> Destination
    /// Adds a button that hides the card.
    var onClose: (() -> Void)?
    var body: some View {
        Card {
            HStack(spacing: 8) {
                NavigationLink(destination: destination) {
                    HStack { Notice(text: text, symbol: symbol, color: Ink.touch).multilineTextAlignment(.leading); Spacer(); Image(systemName: "chevron.right").foregroundStyle(Ink.muted) }
                        .contentShape(.rect)
                }.buttonStyle(PressableStyle())
                if let onClose {
                    Button("common_hide", systemImage: "xmark", action: onClose).labelStyle(.iconOnly).buttonStyle(.plain)
                        .foregroundStyle(Ink.muted).frame(width: 44, height: 44).contentShape(.rect).padding(.vertical, -10).padding(.trailing, -10)
                }
            }
        }
    }
}

/// One airport as a line of the weather table, with the original report below it.
private struct BriefingRow: View {
    @Environment(AppModel.self) private var model
    let waypoint: Waypoint
    let isWide: Bool

    private static let nameWidth: CGFloat = 190

    static var header: some View {
        HStack(spacing: 14) {
            Color.clear.frame(width: nameWidth, height: 1)
            ForEach(["WIND", "VIS", "CLOUD", "QNH", "T / DP"], id: \.self) { column(Text(verbatim: $0).font(.caption.weight(.semibold)).foregroundStyle(Ink.muted)) }
            Image(systemName: "chevron.right").hidden()
        }.accessibilityHidden(true)
    }

    private static func column(_ content: some View) -> some View { content.frame(maxWidth: .infinity, alignment: .leading) }

    var body: some View {
        let report = model.weather.report(for: waypoint.ident), metar = report?.decoded
        VStack(alignment: .leading, spacing: 10) {
            if isWide {
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    name(metar).frame(width: Self.nameWidth, alignment: .leading)
                    if let metar { ForEach(values(metar), id: \.0) { label, value in Self.column(cell(value).accessibilityLabel(Text(verbatim: label + " " + value))) } } else { missing }
                    chevron
                }
            } else {
                HStack(alignment: .firstTextBaseline) { name(metar); Spacer(); chevron }
                if let metar {
                    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                        ForEach(values(metar), id: \.0) { label, value in
                            GridRow { Text(verbatim: label).font(.caption.weight(.semibold)).foregroundStyle(Ink.muted); cell(value) }
                        }
                    }
                } else { missing }
            }
            if let report, let raw = report.metar {
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text(verbatim: raw).font(.footnote.monospaced()).foregroundStyle(Ink.muted).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    if let t = report.metarTime { AgeLabel(date: t, limit: 90).fixedSize() }
                }
                if report.station != waypoint.ident { Notice(text: L("wx_nearest", report.station), symbol: "mappin.and.ellipse", color: Ink.caution).font(.subheadline) }
            }
            notices
        }
        .padding(.vertical, 6).contentShape(.rect)
    }

    private var chevron: some View { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Ink.muted) }

    @ViewBuilder private var missing: some View {
        if model.weather.isLoading { ProgressView().frame(maxWidth: .infinity) }
        else { Text("wx_none").foregroundStyle(Ink.muted).frame(maxWidth: .infinity, alignment: .leading) }
    }

    private func name(_ metar: Metar?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(verbatim: waypoint.ident).font(.title2.weight(.bold))
                if let c = metar?.category { Text(verbatim: c.rawValue).font(.headline).foregroundStyle(c.color) }
            }
            Text(verbatim: waypoint.name).font(.subheadline).foregroundStyle(Ink.muted)
        }.lineLimit(1).minimumScaleFactor(0.8)
    }

    private func cell(_ value: String) -> some View {
        Text(verbatim: value).font(.body.weight(.semibold)).monospacedDigit().foregroundStyle(Ink.text).multilineTextAlignment(.leading).lineLimit(3).minimumScaleFactor(0.75)
    }

    /// Weather such as rain or fog stands with the visibility it causes, cloud layers one below the other.
    private func values(_ m: Metar) -> [(String, String)] {
        let clouds = m.isCavok ? "–" : m.cloudText?.replacingOccurrences(of: ", ", with: "\n") ?? "–"
        let visibility = m.isCavok ? "CAVOK" : m.visibilityText ?? "–"
        return [("WIND", m.windText ?? "–"), ("VIS", m.weather.isEmpty ? visibility : visibility + "\n" + m.weather.joined(separator: " ")), ("CLOUD", clouds),
                ("QNH", m.qnhHpa.map { Fmt.pressure($0) } ?? "–"), ("T / DP", Fmt.temperatures(m))]
    }

    @ViewBuilder private var notices: some View {
        let window = model.briefingWindow
        let critical = model.notams.notams(waypoint.ident, from: window.from, to: window.to).filter(\.category.isCritical)
        let airport = model.airport(waypoint).map { AirportNotice.notices(for: $0, fuelGrade: model.currentAircraft?.fuel.grade).filter(\.isCritical) } ?? []
        ForEach(critical.prefix(3)) { Notice(text: $0.category.title + " · " + $0.id, symbol: $0.category.symbol, color: Ink.warning).font(.subheadline) }
        ForEach(airport, id: \.self) { Notice(text: $0.title, symbol: $0.symbol, color: Ink.caution).font(.subheadline) }
    }
}

/// Wind dial and the main values of a METAR.
struct WeatherPanel: View {
    let metar: Metar
    var runways: [Runway] = []
    var body: some View {
        HStack(spacing: 18) {
            WindDial(direction: metar.windVariable ? nil : metar.windDirection, speed: metar.windSpeed, gust: metar.gust, runways: runways).frame(width: 112, height: 112)
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    Stat(label: "WIND", value: metar.windText ?? "–")
                    Stat(label: "VIS", value: metar.isCavok ? "CAVOK" : metar.visibilityText ?? "–")
                }
                HStack(alignment: .top) {
                    Stat(label: "QNH", value: metar.qnhHpa.map { Fmt.pressure($0) } ?? "–")
                    Stat(label: "T / DP", value: Fmt.temperatures(metar))
                }
                if !metar.isCavok, let clouds = metar.cloudText { Label { Text(verbatim: clouds) } icon: { Image(systemName: "cloud.fill") }.font(.subheadline).monospacedDigit().foregroundStyle(Ink.text) }
                if !metar.weather.isEmpty { Label { Text(verbatim: metar.weather.joined(separator: " ")) } icon: { Image(systemName: "cloud.fog.fill") }.font(.subheadline).foregroundStyle(Ink.caution) }
            }
        }
    }
}

/// Age of a report. Turns amber when it is older than expected.
struct AgeLabel: View {
    @Environment(AppModel.self) private var model
    let date: Date
    let limit: Double
    var body: some View {
        let old = model.now.timeIntervalSince(date) > limit * 60
        Label { Text(verbatim: Fmt.age(date, now: model.now)) } icon: { Image(systemName: old ? "exclamationmark.triangle.fill" : "clock") }
            .font(.subheadline).monospacedDigit().foregroundStyle(old ? Ink.caution : Ink.muted).labelStyle(.titleAndIcon)
    }
}

extension Metar {
    var windText: String? {
        guard let windSpeed else { return nil }
        let from = windVariable ? "VRB" : windDirection.map { Fmt.course($0) } ?? "–"
        return windSpeed < 0.5 ? L("wx_calm") : from + " " + Fmt.windNumber(windSpeed) + (gust.map { " G " + Fmt.windNumber($0) } ?? "") + " " + Units.now.wind.rawValue
    }
    var visibilityText: String? {
        guard let m = visibilityM else { return nil }
        let prefix = visibilityIsMinimum ? "≥ " : "", miles = m / 1609.344
        if Units.now.visibility == .miles { return prefix + Fmt.number(miles, miles < 5 ? 1 : 0) + " mi" }
        return prefix + (m >= 5000 ? Fmt.number(m / 1000) + " km" : Fmt.number(m) + " m")
    }
    var cloudText: String? {
        if isCavok { return "CAVOK" }
        let list = clouds.map { c in c.cover + (c.baseFt.map { "\u{00A0}" + Fmt.altitude($0).replacingOccurrences(of: " ", with: "\u{00A0}") } ?? "") }
        return list.isEmpty ? nil : list.joined(separator: ", ")
    }
}

struct AirportScreen: View {
    @Environment(AppModel.self) private var model
    let waypoint: Waypoint
    var onAction: () -> Void = {}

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
            weather(airport)
            if let airport { details(airport) } else { LinkCard(text: L("airport_no_details"), symbol: "arrow.down.circle") { DownloadsScreen() } }
            ChartsCard(airport: waypoint.ident)
            notams
        }
        .navigationTitle(Text(verbatim: waypoint.ident)).navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.refreshBriefing([waypoint]) }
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

    @ViewBuilder private func weather(_ airport: Airport?) -> some View {
        if let r = model.weather.report(for: waypoint.ident) {
            CardGrid(minimum: 380) {
                if let raw = r.metar, let m = r.decoded {
                    Card {
                        HStack {
                            Text(verbatim: "METAR").font(.headline)
                            if let c = m.category { Chip(text: c.rawValue, color: c.color) }
                            Spacer()
                            if let t = r.metarTime { AgeLabel(date: t, limit: 90) }
                        }
                        if r.station != waypoint.ident { Notice(text: L("wx_nearest", r.station), symbol: "mappin.and.ellipse", color: Ink.caution) }
                        WeatherPanel(metar: m, runways: airport?.runways ?? [])
                        Text(verbatim: raw).font(.callout.monospaced()).foregroundStyle(Ink.muted).textSelection(.enabled)
                    }
                }
                Card {
                    HStack {
                        Text(verbatim: "TAF").font(.headline)
                        Spacer()
                        if let t = r.tafTime { AgeLabel(date: t, limit: 720) }
                    }
                    if let taf = r.taf { Text(verbatim: Self.breakTaf(taf)).font(.callout.monospaced()).textSelection(.enabled) }
                    else { Text("wx_no_taf").foregroundStyle(Ink.muted) }
                }
            }
        } else {
            Card(title: "airport_weather", symbol: "cloud.sun") { if model.weather.isLoading { ProgressView() } else { Text("wx_none").foregroundStyle(Ink.muted) } }
        }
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

    @ViewBuilder private func details(_ a: Airport) -> some View {
        CardGrid(minimum: 380) {
            if !a.runways.isEmpty {
                Card(title: "airport_runways", symbol: "road.lanes") { ForEach(a.runways, id: \.self) { runway($0) } }
            }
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
    }

    private func runway(_ r: Runway) -> some View {
        HStack {
            Text(verbatim: r.designator).font(.title2.weight(.bold)).monospacedDigit().frame(minWidth: 58, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                if let l = r.lengthM { Text(verbatim: length(l, r.widthM)).font(.headline).monospacedDigit() }
                Text(verbatim: r.isClosed ? L("notice_closed") : surface(r.surface)).font(.subheadline).foregroundStyle(r.isClosed ? Ink.warning : Ink.muted)
            }
            Spacer()
            // METAR wind and runway heading are both true.
            if !r.isClosed, let h = r.trueHeading, let m = model.weather.report(for: waypoint.ident)?.decoded, !m.windVariable, let from = m.windDirection, let speed = m.windSpeed, speed >= 0.5 {
                let w = Wind.components(heading: h, windFrom: from, windSpeed: speed)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(verbatim: (w.head >= 0 ? "HW " : "TW ") + Fmt.wind(abs(w.head))).foregroundStyle(w.head >= -0.5 ? Ink.ok : Ink.caution)
                    Text(verbatim: "XW " + Fmt.windNumber(abs(w.cross)) + (abs(w.cross) < 0.5 ? "" : w.cross > 0 ? " R" : " L")).foregroundStyle(Ink.muted)
                }.font(.subheadline.weight(.semibold)).monospacedDigit()
            }
        }.accessibilityElement(children: .combine)
    }

    private func length(_ l: Double, _ width: Double?) -> String {
        let s = Units.now.runway.scale
        return Fmt.number(s.show(l)) + (width.map { " × " + Fmt.number(s.show($0)) } ?? "") + " " + s.symbol
    }

    private func surface(_ code: Int?) -> String {
        switch code {
        case 0: L("surface_asphalt")
        case 1: L("surface_concrete")
        case 2: L("surface_grass")
        case 3: L("surface_sand")
        case 4: L("surface_water")
        case 12: L("surface_gravel")
        case 13: L("surface_earth")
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
