import FlightCore
import SwiftUI

/// Weather, NOTAMs and airport notices for the route.
struct BriefingScreen: View {
    @Environment(AppModel.self) private var model
    @State private var extra: [Waypoint] = []
    @State private var isSearching = false

    var body: some View {
        NavigationStack {
            List {
                if let error = model.weather.error { Section { Notice(text: L("wx_failed", error), symbol: "wifi.exclamationmark", color: Ink.caution) } }
                if let error = model.notams.error { Section { Notice(text: L("notam_failed", error), symbol: "wifi.exclamationmark", color: Ink.caution) } }
                if !model.notams.hasLogin {
                    Section { NavigationLink { SettingsScreen() } label: { Notice(text: L("notam_setup"), symbol: "person.badge.key", color: Ink.touch) } }
                }
                section("brief_route", model.briefingAirports)
                section("brief_other", extra)
            }
            .overlay {
                if model.briefingAirports.isEmpty && extra.isEmpty {
                    ContentUnavailableView { Label("brief_empty", systemImage: "cloud.sun") } description: { Text("brief_empty_detail") } actions: {
                        Button("map_search") { isSearching = true }.buttonStyle(.bordered)
                    }
                }
            }
            .readableWidth()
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
                }
            }
        }
    }

    @ViewBuilder private func section(_ title: LocalizedStringKey, _ airports: [Waypoint]) -> some View {
        if !airports.isEmpty {
            Section(title) { ForEach(airports) { a in NavigationLink { AirportScreen(waypoint: a) } label: { BriefingRow(waypoint: a) } } }
        }
    }
}

private struct BriefingRow: View {
    @Environment(AppModel.self) private var model
    let waypoint: Waypoint
    var body: some View {
        let report = model.weather.report(for: waypoint.ident), metar = report?.decoded, window = model.briefingWindow
        let critical = model.notams.notams(waypoint.ident, from: window.from, to: window.to).filter(\.category.isCritical)
        let notices = model.airport(waypoint).map { AirportNotice.notices(for: $0, fuelGrade: model.currentAircraft?.fuel.grade).filter(\.isCritical) } ?? []
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(verbatim: waypoint.ident).font(.title3.weight(.bold))
                if let c = metar?.category { Chip(text: c.rawValue, color: c.color) }
                Spacer()
                if let t = report?.metarTime { AgeLabel(date: t, limit: 90) }
            }
            Text(verbatim: waypoint.name).font(.subheadline).foregroundStyle(.secondary)
            if let metar {
                if let s = report?.station, s != waypoint.ident { Text(verbatim: L("wx_nearest", s)).font(.subheadline).foregroundStyle(Ink.caution) }
                Text(verbatim: metar.summary).font(.body).monospacedDigit()
            } else if !model.weather.isLoading { Text("wx_none").font(.subheadline).foregroundStyle(.secondary) }
            ForEach(critical.prefix(3)) { Notice(text: $0.category.title + " · " + $0.id, symbol: $0.category.symbol, color: Ink.warning).font(.subheadline) }
            ForEach(notices, id: \.self) { Notice(text: $0.title, symbol: $0.symbol, color: Ink.caution).font(.subheadline) }
        }.padding(.vertical, 4)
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
        return windSpeed < 0.5 ? L("wx_calm") : from + " " + Fmt.number(windSpeed) + (gust.map { " G " + Fmt.number($0) } ?? "") + " kt"
    }
    var visibilityText: String? {
        visibilityM.map { (visibilityIsMinimum ? "≥ " : "") + ($0 >= 5000 ? Fmt.number($0 / 1000) + " km" : Fmt.number($0) + " m") }
    }
    var cloudText: String? {
        if isCavok { return "CAVOK" }
        let list = clouds.map { c in c.cover + (c.baseFt.map { " " + Fmt.number($0) + " ft" } ?? "") }
        return list.isEmpty ? nil : list.joined(separator: ", ")
    }
    var qnhText: String? { qnhHpa.map { "Q\u{00A0}" + String(Int($0)) } }
    var summary: String { [windText, isCavok ? nil : visibilityText, cloudText, weather.isEmpty ? nil : weather.joined(separator: " "), qnhText].compactMap { $0 }.joined(separator: " · ") }
}

struct AirportScreen: View {
    @Environment(AppModel.self) private var model
    let waypoint: Waypoint
    var onAction: () -> Void = {}

    var body: some View {
        let airport = model.airport(waypoint)
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: waypoint.name).font(.title3.weight(.semibold))
                    if let e = waypoint.elevationFt { Text(verbatim: "ELEV " + Fmt.number(e) + " ft").foregroundStyle(.secondary).monospacedDigit() }
                }
                WaypointActions(waypoint: waypoint, onAction: onAction)
            }
            if let airport { notices(airport) }
            weather
            notams
            if let airport { details(airport) } else {
                Section { NavigationLink { DownloadsScreen() } label: { Notice(text: L("airport_no_details"), symbol: "arrow.down.circle", color: Ink.touch) } }
            }
        }
        .readableWidth()
        .navigationTitle(Text(verbatim: waypoint.ident)).navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.refreshBriefing([waypoint]) }
        .task { if model.weather.report(for: waypoint.ident) == nil || (model.notams.hasLogin && model.notams.entries[waypoint.ident] == nil) { await model.refreshBriefing([waypoint]) } }
    }

    @ViewBuilder private func notices(_ a: Airport) -> some View {
        let list = AirportNotice.notices(for: a, fuelGrade: model.currentAircraft?.fuel.grade)
        if !list.isEmpty {
            Section("airport_notices") { ForEach(list, id: \.self) { Notice(text: $0.title, symbol: $0.symbol, color: $0.isCritical ? Ink.warning : Ink.caution) } }
        }
    }

    private var weather: some View {
        Section("airport_weather") {
            if let r = model.weather.report(for: waypoint.ident) {
                if r.station != waypoint.ident { Notice(text: L("wx_nearest", r.station), symbol: "mappin.and.ellipse", color: Ink.caution) }
                if let raw = r.metar, let m = r.decoded {
                    HStack {
                        Text(verbatim: "METAR").font(.headline)
                        if let c = m.category { Chip(text: c.rawValue, color: c.color) }
                        Spacer()
                        if let t = r.metarTime { AgeLabel(date: t, limit: 90) }
                    }
                    if let v = m.windText { ValueRow(title: "wx_wind", value: v) }
                    if let v = m.visibilityText { ValueRow(title: "wx_visibility", value: v) }
                    if let v = m.cloudText { ValueRow(title: "wx_clouds", value: v) }
                    if let t = m.temperature { ValueRow(title: "wx_temperature", value: Fmt.number(t) + " °C" + (m.dewPoint.map { " / " + Fmt.number($0) + " °C" } ?? "")) }
                    if let v = m.qnhHpa { ValueRow(title: "wx_qnh", value: String(Int(v)) + " hPa") }
                    Text(verbatim: raw).font(.callout.monospaced()).textSelection(.enabled)
                }
                if let taf = r.taf {
                    HStack {
                        Text(verbatim: "TAF").font(.headline)
                        Spacer()
                        if let t = r.tafTime { AgeLabel(date: t, limit: 720) }
                    }
                    Text(verbatim: Self.breakTaf(taf)).font(.callout.monospaced()).textSelection(.enabled)
                } else { Text("wx_no_taf").foregroundStyle(.secondary) }
            } else if model.weather.isLoading { ProgressView() } else { Text("wx_none").foregroundStyle(.secondary) }
        }
    }

    /// One change group per line.
    static func breakTaf(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s+(?=(PROB\d\d TEMPO|BECMG|FM\d{6})\b)"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"(?<!PROB\d\d)\s+(?=(TEMPO|PROB\d\d)\b)"#, with: "\n", options: .regularExpression)
    }

    private var notams: some View {
        Section {
            if !model.notams.hasLogin {
                NavigationLink { SettingsScreen() } label: { Notice(text: L("notam_setup"), symbol: "person.badge.key", color: Ink.touch) }
            } else if let entry = model.notams.entries[waypoint.ident] {
                let window = model.briefingWindow, list = model.notams.notams(waypoint.ident, from: window.from, to: window.to)
                HStack {
                    Text(verbatim: list.isEmpty ? L("notam_none") : L("notam_count", "\(list.count)"))
                    Spacer()
                    AgeLabel(date: entry.updated, limit: 720)
                }
                ForEach(list) { NotamRow(notam: $0) }
            } else if model.notams.isLoading { ProgressView() } else { Text("notam_not_loaded").foregroundStyle(.secondary) }
        } header: { Text(verbatim: "NOTAM") }
    }

    @ViewBuilder private func details(_ a: Airport) -> some View {
        Section("airport_fuel") {
            Text(verbatim: a.fuels.isEmpty ? L("notice_no_fuel") : a.fuels.map(\.label).joined(separator: ", ")).foregroundStyle(a.fuels.isEmpty ? Ink.caution : Ink.text)
        }
        if !a.frequencies.isEmpty {
            Section("airport_frequencies") {
                ForEach(a.frequencies, id: \.self) { f in
                    LabeledContent { Text(verbatim: f.value).font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(Ink.text).textSelection(.enabled) } label: { Text(verbatim: f.name ?? "") }
                }
            }
        }
        if !a.runways.isEmpty {
            Section("airport_runways") {
                ForEach(a.runways, id: \.self) { r in
                    LabeledContent {
                        VStack(alignment: .trailing) {
                            if let l = r.lengthM { Text(verbatim: Fmt.number(l) + (r.widthM.map { " × " + Fmt.number($0) } ?? "") + " m").monospacedDigit().foregroundStyle(Ink.text) }
                            Text(verbatim: r.isClosed ? L("notice_closed") : surface(r.surface)).font(.subheadline).foregroundStyle(r.isClosed ? Ink.warning : Ink.muted)
                        }
                    } label: { Text(verbatim: r.designator).font(.title3.weight(.bold)) }
                }
            }
        }
        if let d = model.downloads.countries.first(where: { $0.airports.contains { $0.id == a.id } })?.updated {
            Section { ValueRow(title: "airport_data_from", value: Fmt.day(d)) } footer: { Text(verbatim: "openAIP") }
        }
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
