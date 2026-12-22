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
                        NavigationLink { AirportScreen(waypoint: a, page: .weather) } label: { BriefingRow(waypoint: a, isWide: width != .compact) }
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
