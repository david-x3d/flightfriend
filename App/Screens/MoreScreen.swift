import FlightCore
import SwiftUI

struct MoreScreen: View {
    @Environment(AppModel.self) private var model
    enum Destination: String, Hashable { case aircraft, logs, downloads, settings, sources }
    @State private var path: [Destination] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    link(.aircraft, "more_aircraft", "airplane", model.currentAircraft?.identity.registration)
                    link(.logs, "more_logs", "chart.xyaxis.line", model.logs.isEmpty ? nil : "\(model.logs.count)")
                    link(.downloads, "more_downloads", "arrow.down.circle", model.downloads.records.isEmpty ? nil : "\(model.downloads.records.count)")
                }
                Section {
                    link(.settings, "more_settings", "gearshape", nil)
                    link(.sources, "more_sources", "doc.text", nil)
                }
            }
            .readableWidth()
            .navigationTitle("tab_more").navigationBarTitleDisplayMode(UIDevice.current.userInterfaceIdiom == .pad ? .inline : .large)
            .navigationDestination(for: Destination.self) { d in
                switch d {
                case .aircraft: AircraftList()
                case .logs: LogList()
                case .downloads: DownloadsScreen()
                case .settings: SettingsScreen()
                case .sources: SourcesScreen()
                }
            }
            .onAppear { if Demo.isOn, path.isEmpty, let d = UserDefaults.standard.string(forKey: "open").flatMap(Destination.init(rawValue:)) { path = [d] } }
        }
    }

    private func link(_ d: Destination, _ title: LocalizedStringKey, _ symbol: String, _ badge: String?) -> some View {
        NavigationLink(value: d) {
            LabeledContent { if let badge { Text(verbatim: badge) } } label: { Label(title, systemImage: symbol) }.frame(minHeight: 44)
        }
    }
}

struct SettingsScreen: View {
    @Environment(AppModel.self) private var model
    @State private var key = Keychain.read(.openAIP)
    @State private var user = Keychain.read(.autorouterUser)
    @State private var password = Keychain.read(.autorouterPassword)

    var body: some View {
        @Bindable var model = model
        Form {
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
            Section("set_map") {
                Picker("map_orientation", selection: $model.options.trackUp) {
                    Text("map_north_up").tag(false)
                    Text("map_track_up").tag(true)
                }
                Toggle("set_offline_only", isOn: $model.options.offlineOnly).disabled(model.downloads.pinnedTiles == nil)
            }
            Section { ValueRow(title: "set_version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") }
        }
        .readableWidth()
        .navigationTitle("more_settings").navigationBarTitleDisplayMode(.inline)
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
    ]
    var body: some View {
        List(sources, id: \.0) { name, license, url in
            Link(destination: URL(string: url)!) {
                LabeledContent { Text(verbatim: license) } label: { Text(verbatim: name).foregroundStyle(Ink.text) }.frame(minHeight: 44)
            }
        }
        .readableWidth()
        .navigationTitle("more_sources").navigationBarTitleDisplayMode(.inline)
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
        List {
            if query.isEmpty {
                Section {
                    Label { VStack(alignment: .leading) { Text("dl_world").font(.headline); Text("dl_world_detail").font(.subheadline).foregroundStyle(.secondary) } }
                        icon: { Image(systemName: "globe.europe.africa.fill").foregroundStyle(Ink.ok) }
                }
                if Keychain.read(.openAIP).isEmpty {
                    Section { NavigationLink { SettingsScreen() } label: { Notice(text: L("dl_needs_key"), symbol: "key", color: Ink.touch) } }
                }
                if !active.isEmpty { Section("dl_installed") { ForEach(active) { installed($0) } } }
                if !route.isEmpty { Section("dl_on_route") { ForEach(route) { row($0) } } }
            }
            Section("dl_all") {
                ForEach(all.filter { c in !active.contains { $0.id == c.id } && (query.isEmpty || c.name.localizedStandardContains(query) || c.id == query.uppercased()) }) { row($0) }
            }
        }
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
                    Button("common_cancel") { model.downloads.cancel(c.id) }.buttonStyle(.bordered)
                } else {
                    Button("dl_update", systemImage: "arrow.clockwise") { model.downloads.start(c) }.labelStyle(.iconOnly).buttonStyle(.bordered)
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
