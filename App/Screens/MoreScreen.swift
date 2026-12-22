import FlightCore
import SwiftUI

struct MoreScreen: View {
    @Environment(AppModel.self) private var model
    enum Destination: String, Hashable { case aircraft, logs, downloads, settings, sources, units }
    @Environment(\.horizontalSizeClass) private var width
    @State private var path: [Destination] = []
    @State private var hasKey = false

    var body: some View {
        NavigationStack(path: $path) {
            CardPage {
                NavigationLink(value: Destination.aircraft) { aircraft }.buttonStyle(PressableStyle())
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: width == .compact ? 2 : 4), spacing: 16) {
                    tile(.logs, "more_logs", "chart.xyaxis.line", L("more_count_logs", "\(model.logs.count)"))
                    tile(.downloads, "more_downloads", "arrow.down.circle", L("more_count_countries", "\(model.downloads.records.count)"))
                    tile(.settings, "more_settings", "gearshape", L(hasKey ? "more_key_set" : "more_key_missing"), tint: hasKey ? Ink.muted : Ink.caution)
                    tile(.sources, "more_sources", "doc.text", L("more_licenses"))
                }
            }
            .onAppear { hasKey = !Keychain.read(.openAIP).isEmpty }
            .navigationTitle("tab_more").navigationBarTitleDisplayMode(UIDevice.current.userInterfaceIdiom == .pad ? .inline : .large)
            .navigationDestination(for: Destination.self) { d in
                switch d {
                case .aircraft: AircraftList()
                case .logs: LogList()
                case .downloads: DownloadsScreen()
                case .settings: SettingsScreen()
                case .sources: SourcesScreen()
                case .units: UnitsScreen()
                }
            }
            .onAppear { if Demo.isOn, path.isEmpty, let d = UserDefaults.standard.string(forKey: "open").flatMap(Destination.init(rawValue:)) { path = [d] } }
        }
    }

    private var aircraft: some View {
        Card(title: "more_aircraft", symbol: "airplane") {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: model.currentAircraft?.identity.registration ?? L("ac_empty")).font(.title.weight(.bold)).lineLimit(1).minimumScaleFactor(0.5)
                    if let a = model.currentAircraft {
                        Text(verbatim: [a.identity.icaoType, a.identity.model].filter { !$0.isEmpty }.joined(separator: " · ")).foregroundStyle(Ink.muted).lineLimit(1)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Ink.muted)
            }
        }
    }

    private func tile(_ d: Destination, _ title: LocalizedStringKey, _ symbol: String, _ detail: String, tint: Color = Ink.muted) -> some View {
        NavigationLink(value: d) {
            Card {
                Image(systemName: symbol).font(.title2.weight(.medium)).foregroundStyle(Ink.text).frame(height: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).foregroundStyle(Ink.text)
                    Text(verbatim: detail).font(.subheadline).foregroundStyle(tint)
                }.lineLimit(1).minimumScaleFactor(0.7)
            }
        }.buttonStyle(PressableStyle())
    }
}

struct SettingsScreen: View {
    @Environment(AppModel.self) private var model
    @State private var key = Keychain.read(.openAIP)
    @State private var user = Keychain.read(.autorouterUser)
    @State private var password = Keychain.read(.autorouterPassword)

    var body: some View {
        @Bindable var model = model
        Form { Group {
            Section { NavigationLink { UnitsScreen() } label: { Label("unit_title", systemImage: "ruler") } }
            Section {
                SecureField("set_openaip_key", text: $key).textContentType(.password).autocorrectionDisabled().textInputAutocapitalization(.never)
                    .onChange(of: key) { Keychain.write(key, .openAIP) }
                Link(destination: URL(string: "https://www.openaip.net")!) { Label("set_openaip_link", systemImage: "arrow.up.right.square") }
            } header: { Text(verbatim: "openAIP") } footer: { Text("set_openaip_help") }
            Section {
                TextField("set_autorouter_user", text: $user).keyboardType(.emailAddress).autocorrectionDisabled().textInputAutocapitalization(.never)
                    .onChange(of: user) { Keychain.write(user, .autorouterUser); model.notams.reloadLogin() }
                SecureField("set_autorouter_password", text: $password)
                    .onChange(of: password) { Keychain.write(password, .autorouterPassword); model.notams.reloadLogin() }
                Link(destination: URL(string: "https://www.autorouter.aero")!) { Label("set_autorouter_link", systemImage: "arrow.up.right.square") }
            } header: { Text(verbatim: "NOTAM · autorouter") } footer: { Text("set_autorouter_help") }
            Section {
                Toggle("set_receiver", isOn: $model.usesReceiver)
                if model.usesReceiver { ReceiverStatus() }
            } header: { Text(verbatim: "ADS-B") } footer: { Text("set_receiver_help") }
            Section("set_map") {
                Picker("map_orientation", selection: $model.options.trackUp) {
                    Text("map_north_up").tag(false)
                    Text("map_track_up").tag(true)
                }
                Toggle("set_offline_only", isOn: $model.options.offlineOnly).disabled(model.downloads.pinnedTiles == nil)
            }
            Section {
                Toggle("set_saver", isOn: Bindable(model.power).alwaysSaves)
            } header: { Text("offline_battery") } footer: { Text("set_saver_help") }
            Section { ValueRow(title: "set_version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") }
        }.glassRows() }
        .readableWidth()
        .navigationTitle("more_settings").navigationBarTitleDisplayMode(.inline)
    }
}

/// What the receiver delivers right now.
private struct ReceiverStatus: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let r = model.receiver
        if r.failed { Notice(text: L("receiver_failed"), symbol: "exclamationmark.triangle.fill", color: Ink.warning) }
        else if r.isConnected(model.now) {
            Notice(text: L("receiver_connected", r.name ?? "GDL 90"), symbol: "checkmark.circle.fill", color: Ink.ok)
            ValueRow(title: "receiver_traffic", value: "\(model.traffic.count)")
            ValueRow(title: "receiver_gps", value: L(r.gpsValid ? "common_yes" : "common_no"))
            ValueRow(title: "receiver_attitude", value: L(model.hasReceiverAttitude ? "common_yes" : "common_no"))
        } else { Notice(text: L("receiver_waiting"), symbol: "antenna.radiowaves.left.and.right", color: Ink.muted) }
    }
}

struct SourcesScreen: View {
    private let sources: [(String, String, String)] = [
        ("openAIP", "CC BY-NC 4.0", "https://www.openaip.net"), ("OurAirports", "Public Domain", "https://ourairports.com/data/"),
        ("OpenStreetMap", "ODbL 1.0", "https://www.openstreetmap.org/copyright"), ("OpenFreeMap / OpenMapTiles", "MIT / CC BY 4.0", "https://openfreemap.org"),
        ("AWS Terrain Tiles", "SRTM, EU-DEM, …", "https://github.com/tilezen/joerd/blob/master/docs/attribution.md"),
        ("Natural Earth", "Public Domain", "https://www.naturalearthdata.com"), ("NOAA Aviation Weather Center", "Public Domain", "https://aviationweather.gov"),
        ("autorouter / EUROCONTROL EAD", "autorouter.aero", "https://www.autorouter.aero"), ("World Magnetic Model 2025", "Public Domain", "https://www.ncei.noaa.gov/products/world-magnetic-model"),
        ("MapLibre Native", "BSD 2-Clause", "https://maplibre.org"), ("Noto Sans", "SIL OFL 1.1", "https://fonts.google.com/noto"),
        ("FlightGear, © 2013 Robin A. Peel", "GPL 2.0+", "https://gitlab.com/flightgear/fgdata"),
        ("timezone-boundary-builder", "ODbL 1.0", "https://github.com/evansiroky/timezone-boundary-builder"),
    ]
    var body: some View {
        List(sources, id: \.0) { name, license, url in
            Link(destination: URL(string: url)!) {
                LabeledContent { Text(verbatim: license) } label: { Text(verbatim: name).foregroundStyle(Ink.text) }.frame(minHeight: 44)
            }.glassRows()
        }
        .readableWidth()
        .navigationTitle("more_sources").navigationBarTitleDisplayMode(.inline)
    }
}

/// Worldwide waypoints from 2013, loaded only when the user asks for them.
private struct OldFixSection: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let store = model.oldFixes
        Section {
            HStack(spacing: 12) {
                Label { VStack(alignment: .leading) {
                    Text("fixes_title").font(.headline)
                    Text(verbatim: store.fixes.isEmpty ? L("fixes_size") : L("fixes_count", store.fixes.count.formatted())).font(.subheadline).foregroundStyle(.secondary)
                } } icon: { Image(systemName: "triangle").foregroundStyle(store.fixes.isEmpty ? Ink.muted : Ink.ok) }
                Spacer(minLength: 8)
                if store.isLoading { ProgressView() }
                else if store.fixes.isEmpty { Button("dl_start") { Task { await store.download() } }.glassButton() }
                else { Image(systemName: "checkmark.circle.fill").foregroundStyle(Ink.ok).accessibilityHidden(true) }
            }
            .frame(minHeight: 44)
            .swipeActions { if !store.fixes.isEmpty { Button("common_delete", systemImage: "trash", role: .destructive) { store.delete() } } }
            if let e = store.error { Notice(text: e, symbol: "exclamationmark.triangle.fill", color: Ink.caution).font(.subheadline) }
        } footer: { Text("fixes_help") }
    }
}

/// Chart files the user adds, for example from open flightmaps.
private struct OverlaySection: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Section {
            ForEach(model.overlays.overlays) { o in
                Toggle(isOn: Binding(get: { o.isOn }, set: { _ in model.overlays.toggle(o) })) { Text(verbatim: o.name).lineLimit(2) }
                    .swipeActions { Button("common_delete", systemImage: "trash", role: .destructive) { model.overlays.delete(o) } }
            }
            if model.overlays.isAdding { ProgressView() } else { Button("overlay_add", systemImage: "plus") { pick() } }
            if let e = model.overlays.error { Notice(text: e, symbol: "exclamationmark.triangle.fill", color: Ink.caution).font(.subheadline) }
        } header: { Text("overlay_title") } footer: { Text("overlay_help") }
    }

    private func pick() {
        FilePicker.open {
            switch $0 {
            case .success(let files): for file in files { Task { await model.overlays.add(file) } }
            case .failure(let error): model.overlays.report(error.localizedDescription)
            }
        }
    }
}

struct DownloadsScreen: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var pending: WorldData.Country?
    @State private var estimate: Int64?

    var body: some View {
        let all = model.world.countries.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
        let active = all.filter { model.downloads.records[$0.id] != nil || model.downloads.jobs[$0.id] != nil || model.downloads.errors[$0.id] != nil }
        let route = model.missingCountries.filter { c in !active.contains { $0.id == c.id } }
        List { Group {
            if query.isEmpty {
                Section {
                    Label { VStack(alignment: .leading) { Text("dl_world").font(.headline); Text("dl_world_detail").font(.subheadline).foregroundStyle(.secondary) } }
                        icon: { Image(systemName: "globe.europe.africa.fill").foregroundStyle(Ink.ok) }
                }
                if Keychain.read(.openAIP).isEmpty {
                    Section { NavigationLink { SettingsScreen() } label: { Notice(text: L("dl_needs_key"), symbol: "key", color: Ink.touch) } }
                }
                OldFixSection()
                OverlaySection()
                if !active.isEmpty { Section("dl_installed") { ForEach(active) { installed($0) } } }
                if !route.isEmpty { Section("dl_on_route") { ForEach(route) { row($0) } } }
            }
            Section("dl_all") {
                ForEach(all.filter { c in !active.contains { $0.id == c.id } && (query.isEmpty || c.name.localizedStandardContains(query) || c.id == query.uppercased()) }) { row($0) }
            }
        }.glassRows() }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("dl_search"))
        .readableWidth()
        .navigationTitle("more_downloads").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(pending?.name ?? "", isPresented: Binding(get: { pending != nil && estimate != nil }, set: { if !$0 { pending = nil; estimate = nil } }), titleVisibility: .visible, presenting: pending) { c in
            Button("dl_start") { model.downloads.start(c) }
            Button("common_cancel", role: .cancel) {}
        } message: { _ in Text(verbatim: L("dl_estimate", (estimate ?? 0).formatted(.byteCount(style: .file)))) }
        .task(id: pending?.id) {
            guard let c = pending else { return }
            estimate = await Task.detached { DownloadManager.estimate(c) }.value
        }
    }

    private func row(_ c: WorldData.Country) -> some View {
        Button { pending = c } label: {
            HStack {
                Text(verbatim: c.name).foregroundStyle(Ink.text)
                Spacer()
                if pending?.id == c.id && estimate == nil { ProgressView() } else { Image(systemName: "arrow.down.circle").font(.title3) }
            }.frame(minHeight: 44).contentShape(.rect)
        }
    }

    private func installed(_ c: WorldData.Country) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(verbatim: c.name).font(.headline)
                Spacer()
                if model.downloads.jobs[c.id] != nil {
                    Button("common_cancel") { model.downloads.cancel(c.id) }.glassButton()
                } else {
                    Button("dl_update", systemImage: "arrow.clockwise") { model.downloads.start(c) }.labelStyle(.iconOnly).glassButton()
                }
            }
            if let job = model.downloads.jobs[c.id] {
                ProgressView(value: min(1, job.fraction)) { Text(verbatim: L("dl_step_\(job.step.rawValue)")).font(.subheadline) }
            } else if let r = model.downloads.records[c.id] {
                Text(verbatim: Fmt.day(r.updated) + " · " + r.bytes.formatted(.byteCount(style: .file))).font(.subheadline).foregroundStyle(.secondary)
                HStack(spacing: 14) { part("dl_step_navData", r.hasNavData); part("dl_step_terrain", r.terrainTiles > 0); part("dl_step_map", r.hasMap) }.font(.caption)
            }
            if let e = model.downloads.errors[c.id] { Notice(text: e, symbol: "exclamationmark.triangle.fill", color: Ink.caution).font(.subheadline) }
        }
        .padding(.vertical, 4)
        .swipeActions { Button("common_delete", systemImage: "trash", role: .destructive) { model.downloads.delete(c, all: model.world.countries) } }
    }

    private func part(_ title: LocalizedStringKey, _ on: Bool) -> some View {
        Label(title, systemImage: on ? "checkmark.circle.fill" : "minus.circle").foregroundStyle(on ? Ink.ok : Ink.muted)
    }
}
