import FlightCore
import SwiftUI

struct MapScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var width
    @State private var isFollowing = true
    @State private var selection: MapSelection?
    @State private var isShowingLayers = false
    @State private var isSearching = false
    @State private var isChangingRoute = false
    @AppStorage("splitView", store: Storage.defaults) private var isSplitOn = false
    @State private var isWide = true

    /// Two views need the room of an iPad.
    private var canSplit: Bool { width == .regular }
    private var isSplit: Bool { isSplitOn && canSplit }

    var body: some View {
        // Side by side in landscape, one above the other in portrait.
        SplitStage(isSplit: isSplit, isWide: isWide) {
            MapView(isFollowing: $isFollowing, onSelect: { selection = $0 }, insets: UIEdgeInsets(top: isSplit && isWide ? 190 : 130, left: 0, bottom: 60, right: 0))
                .ignoresSafeArea()
        } controls: { overlay } vision: { VisionScreen(isSplit: true, insets: $0) }
        .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { isWide = $0 }
    }

    private var overlay: some View {
        // Empty space lets touches through to the map.
        Color.clear.allowsHitTesting(false)
            .overlay(alignment: .top) {
                VStack(spacing: 10) {
                    DataFieldBar(count: 8, twoRows: isSplit && isWide)
                    MapAlerts(isVision: isSplit)
                }
                .padding(.horizontal, 12).padding(.top, 6)
            }
            .overlay(alignment: .bottomTrailing) { if model.newRoute == nil { controls.padding(12).padding(.bottom, 8) } }
            .overlay(alignment: .bottom) {
                if let route = model.newRoute { NewRouteCard(route: route).padding(12).transition(.move(edge: .bottom).combined(with: .opacity)) }
                else {
                    VStack(spacing: 10) {
                        if model.beforeChange != nil { UndoRouteBar().transition(.move(edge: .bottom).combined(with: .opacity)) }
                        if model.simulator != nil { SimulationBar() }
                    }.padding(.bottom, 14).padding(.horizontal, 76)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if model.isRecording, model.newRoute == nil {
                    Button { isChangingRoute = true } label: {
                        Label("route_change", systemImage: "arrow.triangle.swap").font(.headline).padding(.horizontal, 18).frame(minHeight: 56).contentShape(.capsule)
                            .glass(.capsule, tint: Ink.bg.opacity(0.4), interactive: true)
                    }
                    .buttonStyle(.plain).foregroundStyle(Ink.touch).padding(.leading, 12).padding(.bottom, model.simulator == nil ? 40 : 76).accessibilityIdentifier("route-change")
                }
            }
            .animation(.snappy, value: model.newRoute == nil).animation(.snappy, value: model.beforeChange == nil)
            .onChange(of: model.newRoute == nil) { isFollowing = model.newRoute == nil }
            .sheet(isPresented: $isChangingRoute) { ImportSheet(isRouteChange: true) { _ in }.glassSheet() }
            .sheet(item: $selection) { MapSelectionSheet(selection: $0).glassSheet() }
            .sheet(isPresented: $isShowingLayers) { LayerSheet().glassSheet() }
            .sheet(isPresented: $isSearching) {
                WaypointSearch(title: "map_search") { w in
                    isSearching = false
                    // Let the first sheet close before the next one opens.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                        selection = MapSelection(coordinate: w.coordinate, waypoints: [w], airspaces: [])
                    }
                }.glassSheet()
            }
            .task {
                guard let name = Demo.sheet else { return }
                isSplitOn = name == "split"
                try? await Task.sleep(for: .seconds(4))
                let point = Coordinate(47.95, 10.05)
                switch name {
                case "point": selection = MapSelection(coordinate: point, waypoints: model.index.search("EDMM", near: point).prefix(1).map { $0 }, airspaces: [])
                case "airport": selection = MapSelection(coordinate: point, waypoints: model.plan.waypoints.suffix(1).map { $0 }, airspaces: [])
                case "layers": isShowingLayers = true
                case "search": isSearching = true
                case "change": isChangingRoute = true
                case "preview", "changed":
                    _ = model.applyRoute(UserDefaults.standard.string(forKey: "new") ?? "")
                    if name == "changed" { model.useNewRoute() }
                default: break
                }
            }
    }

    private var controls: some View {
        GlassGroup(spacing: 4) { VStack(spacing: 10) {
            button("magnifyingglass", "map_search") { isSearching = true }
            button("square.3.layers.3d", "map_layers") { isShowingLayers = true }
            button(model.options.trackUp ? "location.north.line.fill" : "n.circle", model.options.trackUp ? "map_track_up" : "map_north_up") {
                model.options.trackUp.toggle()
                isFollowing = true
            }
            button(isFollowing ? "location.fill" : "location", "map_center") { isFollowing = true }
            if canSplit {
                button(isSplit ? "rectangle" : isWide ? "rectangle.split.2x1" : "rectangle.split.1x2", isSplit ? "map_split_off" : "map_split") { isSplitOn.toggle() }
            }
        } }
        .sensoryFeedback(.selection, trigger: model.options.trackUp)
    }

    private func button(_ symbol: String, _ label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.title3.weight(.semibold)).contentTransition(.symbolEffect(.replace)).frame(width: 56, height: 56).contentShape(.circle)
                .glass(.circle, tint: Ink.bg.opacity(0.4), interactive: true)
        }
        .buttonStyle(.plain).foregroundStyle(Ink.touch)
        .accessibilityLabel(Text(label))
    }
}

/// Position, terrain and fuel state shared by the map and the 3D view.
struct MapAlerts: View {
    /// The 3D view needs terrain at any speed, the map only in flight.
    var isVision = false
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 8) {
            switch model.terrainAlert {
            case .warning: AlertBanner(text: "alert_terrain_warning", symbol: "mountain.2.fill", color: Ink.warning)
            case .caution: AlertBanner(text: "alert_terrain_caution", symbol: "mountain.2.fill", color: Ink.caution)
            case .none: EmptyView()
            }
            if model.isTerrainMissing, isVision || (model.fix?.groundSpeed ?? 0) > 40 {
                AlertBanner(text: "alert_terrain_missing", symbol: "mountain.2", color: Ink.caution)
            }
            if let t = model.traffic.first, t.threat == .close { AlertBanner(message: trafficText(t), symbol: "airplane", color: Ink.warning) }
            else if model.isReceiverLost { AlertBanner(text: "alert_receiver_lost", symbol: "antenna.radiowaves.left.and.right.slash", color: Ink.caution) }
            if model.isFuelLow { AlertBanner(text: "alert_fuel", symbol: "fuelpump.fill", color: Ink.warning) }
            switch model.positionState {
            case .denied:
                Button { openURL(URL(string: UIApplication.openSettingsURLString)!) } label: {
                    AlertBanner(text: "alert_gps_denied", symbol: "location.slash.fill", color: Ink.caution)
                }
            case .stale where model.location.isReduced, .poor where model.location.isReduced:
                Button { openURL(URL(string: UIApplication.openSettingsURLString)!) } label: {
                    AlertBanner(text: "alert_gps_reduced", symbol: "location.slash.fill", color: Ink.warning)
                }
            case .stale where model.hasOnlyRoughPosition: AlertBanner(text: "alert_no_gps", symbol: "location.slash", color: Ink.caution)
            case .stale: AlertBanner(text: "alert_gps_lost", symbol: "location.slash.fill", color: Ink.warning)
            case .poor: AlertBanner(text: "alert_gps_poor", symbol: "location.fill.viewfinder", color: Ink.caution)
            case .searching: AlertBanner(text: "alert_gps_searching", symbol: "location.magnifyingglass", color: Ink.muted)
            case .off, .good, .simulated: EmptyView()
            }
        }
    }
}

extension MapAlerts {
    /// "Traffic 2 o'clock, 0.8 NM, +03" as seen from the present track.
    fileprivate func trafficText(_ t: Traffic) -> String {
        var parts: [String] = []
        if let bearing = t.bearing, let track = model.fix?.track {
            let hour = Int((Geo.normalize(bearing - track) / 30).rounded()) % 12
            parts.append(L("alert_traffic_clock", "\(hour == 0 ? 12 : hour)"))
        } else { parts.append(L("alert_traffic")) }
        if let d = t.distanceNM { parts.append(Fmt.dist(d)) }
        parts.append(t.altitudeLabel.isEmpty ? L("alert_traffic_no_altitude") : t.altitudeLabel)
        return parts.joined(separator: ", ")
    }
}

struct SimulationBar: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        HStack(spacing: 12) {
            Chip(text: "SIM", color: Ink.caution)
            ProgressView(value: model.simulatedMinute, total: max(0.1, model.simulator?.duration ?? 1)).frame(maxWidth: 160)
            Menu {
                Picker("sim_speed", selection: $model.simulationSpeed) {
                    ForEach([1.0, 5, 20, 60], id: \.self) { Text(verbatim: "\(Int($0))×").tag($0) }
                }
            } label: { Text(verbatim: "\(Int(model.simulationSpeed))×").font(.headline).monospacedDigit().frame(minWidth: 44, minHeight: 44) }
            Button("sim_stop", systemImage: "stop.fill") { model.stopSimulation() }.labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
        }
        .padding(.horizontal, 14).glass(.capsule, tint: Ink.bg.opacity(0.5))
    }
}

struct LayerSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form { Group {
                Section {
                    Picker("map_orientation", selection: $model.options.trackUp) {
                        Text("map_north_up").tag(false)
                        Text("map_track_up").tag(true)
                    }.pickerStyle(.segmented)
                }
                Section {
                    Toggle("layer_airspaces", isOn: $model.options.airspaces)
                    Toggle("layer_navaids", isOn: $model.options.navaids)
                    Toggle("layer_points", isOn: $model.options.reportingPoints)
                    Toggle("layer_obstacles", isOn: $model.options.obstacles)
                    Toggle("layer_relief", isOn: $model.options.relief)
                    if model.usesReceiver { Toggle("layer_traffic", isOn: Binding(get: { model.options.showsTraffic }, set: { model.options.traffic = $0 })) }
                } footer: { if model.downloads.countries.isEmpty { Text("layer_needs_download") } }
                if !model.overlays.overlays.isEmpty {
                    Section("overlay_title") {
                        ForEach(model.overlays.overlays) { o in
                            Toggle(isOn: Binding(get: { o.isOn }, set: { _ in model.overlays.toggle(o) })) { Text(verbatim: o.name).lineLimit(2) }
                        }
                    }
                }
            }.glassRows() }
            .glassPage()
            .navigationTitle("map_layers").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("common_done") { dismiss() } }
        }
    }
}

struct MapSelectionSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let selection: MapSelection

    var body: some View {
        NavigationStack {
            Group {
                if selection.waypoints.count == 1, selection.airspaces.isEmpty, selection.waypoints[0].kind == .airport {
                    AirportScreen(waypoint: selection.waypoints[0], onAction: { dismiss() })
                } else { list }
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("common_done") { dismiss() } } }
        }
    }

    private var list: some View {
        CardPage {
            Card(title: "map_this_point", symbol: "mappin.and.ellipse") {
                Text(verbatim: Fmt.coordinate(selection.coordinate)).font(.headline).monospacedDigit().textSelection(.enabled)
                if let ft = model.terrain.elevationFt(selection.coordinate) { ValueRow(title: "map_ground", value: Fmt.altitude(ft)) }
                WaypointActions(waypoint: point) { dismiss() }
            }
            if !selection.waypoints.isEmpty {
                Card(title: "map_nearby", symbol: "airplane.circle") {
                    ForEach(selection.waypoints) { w in
                        if w.id != selection.waypoints.first?.id { Divider() }
                        NavigationLink { detail(w) } label: {
                            HStack { WaypointRow(waypoint: w); Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Ink.muted) }
                                .frame(minHeight: 44).contentShape(.rect)
                        }.buttonStyle(PressableStyle())
                    }
                }
            }
            if !selection.airspaces.isEmpty {
                Card(title: "layer_airspaces", symbol: "square.dashed") {
                    ForEach(selection.airspaces) { a in
                        if a.id != selection.airspaces.first?.id { Divider() }
                        AirspaceRow(airspace: a)
                    }
                }
            }
        }
        .navigationTitle("map_selection").navigationBarTitleDisplayMode(.inline)
    }

    private var point: Waypoint { Waypoint(kind: .map, ident: L("map_point"), coordinate: selection.coordinate) }

    @ViewBuilder private func detail(_ w: Waypoint) -> some View {
        if w.kind == .airport { AirportScreen(waypoint: w, onAction: { dismiss() }) } else { NavaidScreen(waypoint: w) { dismiss() } }
    }
}

struct AirspaceRow: View {
    let airspace: Airspace
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: airspace.name).font(.headline)
                Text(verbatim: [airspace.typeLabel, airspace.frequency, airspace.byNotam ? "NOTAM" : nil].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(color)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                Text(verbatim: airspace.upper.label(in: Units.now.altitude))
                Divider().frame(width: 70)
                Text(verbatim: airspace.lower.label(in: Units.now.altitude))
            }.font(.subheadline.weight(.semibold)).monospacedDigit().fixedSize()
        }
        .accessibilityElement(children: .combine)
    }
    private var color: Color {
        switch airspace.style {
        case .restricted: Ink.warning
        case .controlled: Color(hex: 0x7FA8FF)
        case .zone: Ink.ok
        case .other: Ink.muted
        }
    }
}

/// Direct-To and add to route, as large buttons side by side.
struct WaypointActions: View {
    @Environment(AppModel.self) private var model
    let waypoint: Waypoint
    var onAction: () -> Void
    @State private var added = false
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { buttons }
            VStack(spacing: 10) { buttons }
        }
        .controlSize(.large).font(.headline).sensoryFeedback(.success, trigger: added)
    }
    @ViewBuilder private var buttons: some View {
        Button { model.directTo(waypoint); onAction() } label: {
            Label("action_direct", systemImage: "arrow.turn.up.right").lineLimit(1).frame(maxWidth: .infinity, minHeight: 32)
        }.glassButton(prominent: true)
        Button { model.append(waypoint); added = true; onAction() } label: {
            Label("action_add", systemImage: added ? "checkmark" : "plus").lineLimit(1).frame(maxWidth: .infinity, minHeight: 32)
        }.glassButton()
    }
}

struct NavaidScreen: View {
    @Environment(AppModel.self) private var model
    let waypoint: Waypoint
    var onAction: () -> Void = {}
    var body: some View {
        CardPage {
            Card { WaypointActions(waypoint: waypoint, onAction: onAction) }
            Card {
                if !waypoint.name.isEmpty { ValueRow(title: waypoint.name == OldFixes.label ? "fixes_from" : "common_name", value: waypoint.name) }
                if let n = model.downloads.countries.lazy.flatMap(\.navaids).first(where: { $0.ident == waypoint.ident && Geo.distance($0.coordinate, waypoint.coordinate) < 3 }) {
                    ValueRow(title: "airport_type", value: n.typeName)
                    if let f = n.frequency { ValueRow(title: "airport_frequency", value: f) }
                }
                ValueRow(title: "common_position", value: Fmt.coordinate(waypoint.coordinate))
            }
        }
        .navigationTitle(Text(verbatim: waypoint.ident)).navigationBarTitleDisplayMode(.inline)
    }
}

/// Search over downloaded data and the world directory.
struct WaypointSearch: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let title: LocalizedStringKey
    let onPick: (Waypoint) -> Void
    @State private var text = ""
    @State private var results: [Waypoint] = []
    @State private var isPresented = true

    var body: some View {
        NavigationStack {
            List(results) { w in
                Button { onPick(w) } label: { WaypointRow(waypoint: w, detail: distance(w)).frame(minHeight: 44) }.buttonStyle(.plain).glassRows()
            }
            .glassPage()
            .overlay {
                if text.isEmpty { ContentUnavailableView("search_hint", systemImage: "magnifyingglass", description: Text("search_hint_detail")) }
                else if results.isEmpty { ContentUnavailableView.search(text: text) }
            }
            .searchable(text: $text, isPresented: $isPresented, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("search_prompt"))
            .autocorrectionDisabled().textInputAutocapitalization(.characters)
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("common_cancel") { dismiss() } } }
            .task(id: text) {
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                let index = model.index, query = text, near = reference
                let found = await Task.detached { index.search(query, near: near) }.value
                if !Task.isCancelled { results = found }
            }
        }
    }
    private var reference: Coordinate? { model.plan.waypoints.last?.coordinate ?? model.fix?.coordinate }
    private func distance(_ w: Waypoint) -> String? { reference.map { Fmt.dist(Geo.distance($0, w.coordinate)) } }
}
