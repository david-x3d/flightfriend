import FlightCore
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// Approach plates and other PDF charts of one airport.
struct ChartsCard: View {
    @Environment(AppModel.self) private var model
    let airport: String
    @State private var viewing: AirportChart?
    @State private var isPicking = false

    var body: some View {
        let store = model.charts, list = store.charts(airport), isLoading = store.loading.contains(airport)
        Card(title: "charts_title", symbol: "doc.text.image") {
            if let updated = store.listings[airport]?.updated {
                HStack {
                    Text(verbatim: L("charts_count", "\(list.filter { store.stored[$0.id] != nil }.count)", "\(list.count)")).monospacedDigit()
                    Spacer()
                    // AIP charts change with the 28 day AIRAC cycle, sometimes in between.
                    AgeLabel(date: updated, limit: 28 * 1440)
                }
            }
            ForEach(AirportChart.Category.allCases, id: \.self) { category in
                let charts = list.filter { $0.category == category }
                if !charts.isEmpty {
                    Text(verbatim: L("chartcat_\(category.rawValue)")).font(.subheadline.weight(.semibold)).foregroundStyle(Ink.muted).padding(.top, 4)
                    ForEach(charts) { row($0) }
                }
            }
            if list.isEmpty, !isLoading { Text(model.notams.hasLogin ? "charts_none" : "charts_no_login").font(.subheadline).foregroundStyle(Ink.muted) }
            if let e = store.error { Notice(text: e, symbol: "exclamationmark.triangle.fill", color: Ink.caution).font(.subheadline) }
            HStack(spacing: 12) {
                if model.notams.hasLogin {
                    Button { Task { await store.downloadAll(airport, login: model.notams) } } label: {
                        Group { if isLoading { ProgressView() } else { Label("charts_load", systemImage: "arrow.down.circle").lineLimit(1) } }.frame(maxWidth: .infinity, minHeight: 32)
                    }.glassButton(prominent: true).disabled(isLoading)
                }
                Button { isPicking = true } label: { Label("charts_add", systemImage: "plus").lineLimit(1).frame(maxWidth: .infinity, minHeight: 32) }.glassButton()
            }.controlSize(.large)
        }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.pdf], allowsMultipleSelection: true) {
            if case .success(let files) = $0 { store.add(files, airport: airport) }
        }
        .fullScreenCover(item: $viewing) { ChartViewer(chart: $0) }
    }

    private func row(_ c: AirportChart) -> some View {
        let store = model.charts, isStored = store.stored[c.id] != nil
        return Button {
            if isStored { viewing = c } else { Task { await store.download(c, login: model.notams); if store.stored[c.id] != nil { viewing = c } } }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: c.title).foregroundStyle(Ink.text).multilineTextAlignment(.leading)
                    if store.isOutdated(c) { Text("charts_outdated").font(.subheadline).foregroundStyle(Ink.caution) }
                }
                Spacer(minLength: 8)
                if store.loading.contains(c.id) { ProgressView() }
                else { Image(systemName: isStored ? "chevron.right" : "arrow.down.circle").foregroundStyle(Ink.muted) }
            }.frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(PressableStyle())
        .contextMenu { if isStored { Button("common_delete", systemImage: "trash", role: .destructive) { store.delete(c) } } }
    }
}

struct ChartViewer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let chart: AirportChart
    @AppStorage("chartNight") private var isNight = true

    var body: some View {
        NavigationStack {
            PDFPage(url: model.charts.url(chart))
                .modifier(NightColors(isOn: isNight))
                .background(isNight ? Color.black : .white).ignoresSafeArea(edges: .bottom)
                .safeAreaInset(edge: .top) {
                    if model.charts.isOutdated(chart) { AlertBanner(text: "charts_outdated", symbol: "exclamationmark.triangle.fill", color: Ink.caution).padding(8) }
                }
                .navigationTitle(Text(verbatim: chart.airport + " · " + chart.title)).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button("charts_night", systemImage: isNight ? "sun.max" : "moon") { isNight.toggle() } }
                    ToolbarItem(placement: .confirmationAction) { Button("common_done") { dismiss() } }
                }
        }
    }
}

/// White paper is blinding at night. Turning the hue back keeps red red.
private struct NightColors: ViewModifier {
    let isOn: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if isOn { content.colorInvert().hueRotation(.degrees(180)) } else { content }
    }
}

private struct PDFPage: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = PDFDocument(url: url)
        view.autoScales = true
        view.backgroundColor = .white
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {}
}

/// Shows what is on the device for this flight and loads the rest with one tap.
struct OfflineCard: View {
    @Environment(AppModel.self) private var model
    @State private var isLoading = false

    var body: some View {
        let s = model.offlineState
        Card(title: "offline_title", symbol: "arrow.down.circle") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 16, alignment: .topLeading)], alignment: .leading, spacing: 12) {
                item("offline_map", s.isLoadingCountries ? L("offline_loading") : s.missingCountries.isEmpty ? L("offline_ready") : s.missingCountries.map(\.name).joined(separator: ", "),
                     isReady: s.missingCountries.isEmpty && !s.isLoadingCountries)
                item("offline_nav", s.hasNavData ? L("offline_ready") : L(Keychain.read(.openAIP).isEmpty ? "offline_no_key" : "offline_missing"), isReady: s.hasNavData)
                item("dl_step_terrain", model.missingTerrain.map { L($0.isEmpty ? "offline_ready" : "offline_missing") } ?? "–", isReady: model.missingTerrain?.isEmpty == true)
                item("offline_weather", s.weather.map { Fmt.age($0, now: model.now) } ?? L("offline_missing"), isReady: s.weather != nil)
                if model.notams.hasLogin || !model.notams.isSetupHidden { item("offline_notam", model.notams.hasLogin ? s.notams.map { Fmt.age($0, now: model.now) } ?? L("offline_missing") : L("offline_no_login"), isReady: s.notams != nil) }
                item("charts_title", model.notams.hasLogin ? L(s.charts ? "offline_ready" : "offline_missing") : L("offline_no_login"), isReady: s.charts)
                item("offline_gps", gps, isReady: model.positionState == .good)
                item("offline_battery", battery, isReady: model.power.isCharging || (model.power.level ?? 0) >= 0.5)
            }
            .task(id: model.plan.waypoints.map(\.coordinate)) { await model.checkTerrain() }
            Button {
                isLoading = true
                Task { await model.prepareOffline(); isLoading = false }
            } label: {
                Group { if isLoading { ProgressView() } else { Text("offline_load") } }.frame(maxWidth: .infinity, minHeight: 32)
            }.glassButton().controlSize(.large).disabled(isLoading)
        }
    }

    private var gps: String {
        if model.simulator != nil { return "SIM" }
        if model.location.isReduced { return L("alert_gps_reduced") }
        guard model.positionState == .good, let fix = model.fix else { return L("offline_gps_wait") }
        return "± " + Fmt.number(fix.horizontalAccuracyM) + " m"
    }

    private var battery: String {
        guard let level = model.power.level else { return "–" }
        return level.formatted(.percent.precision(.fractionLength(0))) + (model.power.isCharging ? " · " + L("offline_charging") : "")
    }

    private func item(_ title: LocalizedStringKey, _ detail: String, isReady: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: isReady ? "checkmark.circle.fill" : "circle").foregroundStyle(isReady ? Ink.ok : Ink.muted)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.headline)
                Text(verbatim: detail).font(.subheadline).foregroundStyle(Ink.muted).lineLimit(2)
            }
        }.accessibilityElement(children: .combine)
    }
}
