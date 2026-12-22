import Charts
import FlightCore
import SwiftUI

struct PlanScreen: View {
    @Environment(AppModel.self) private var model
    @State private var page = Page.route
    @State private var isShowingSaved = false
    enum Page: String, CaseIterable, Identifiable { case route, legs, fuel; var id: String { rawValue } }

    var body: some View {
        NavigationStack {
            Group {
                switch page {
                case .route: RoutePage()
                case .legs: LegsPage()
                case .fuel: FuelPage()
                }
            }
            .readableWidth()
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 10) {
                    Picker("tab_plan", selection: $page) { ForEach(Page.allCases) { Text(verbatim: L("planpage_\($0.rawValue)")).tag($0) } }
                        .pickerStyle(.segmented).frame(maxWidth: 520)
                    if model.result != nil { PlanSummary() }
                }
                .padding(.horizontal, 16).padding(.vertical, 8).frame(maxWidth: .infinity).background(.bar)
            }
            .navigationTitle(model.plan.title.isEmpty ? L("tab_plan") : model.plan.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("plan_saved", systemImage: "folder") { isShowingSaved = true } }
                ToolbarItem(placement: .primaryAction) {
                    if model.simulator == nil {
                        Button("sim_start", systemImage: "play.fill") { model.startSimulation(); model.tab = .map }.disabled(model.result == nil)
                    } else { Button("sim_stop", systemImage: "stop.fill") { model.stopSimulation() } }
                }
            }
            .sheet(isPresented: $isShowingSaved) { SavedPlans() }
            .onAppear { if let p = UserDefaults.standard.string(forKey: "page").flatMap(Page.init(rawValue:)), Demo.isOn { page = p } }
        }
    }
}

/// Distance, ETE, ETA and fuel, always visible above the pages.
private struct PlanSummary: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let r = model.result {
            let eta = model.plan.departureTime.addingTimeInterval(r.minutes * 60), unit = model.currentAircraft?.fuel.unit ?? .liters
            HStack(alignment: .top) {
                item("DIST", Fmt.distance(r.distance) + " NM")
                item("ETE", Fmt.duration(minutes: r.minutes) + " h")
                item("ETA", Fmt.utc(eta), Fmt.local(eta) + " LT")
                item("FUEL", Fmt.fuel(r.used, unit), color: model.plan.blockFuel > 0 ? r.isFuelSufficient ? Ink.ok : Ink.warning : Ink.text)
            }.frame(maxWidth: 640)
        }
    }
    private func item(_ label: String, _ value: String, _ second: String? = nil, color: Color = Ink.text) -> some View {
        VStack(spacing: 1) {
            Text(verbatim: label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(verbatim: value).font(.headline).monospacedDigit().foregroundStyle(color)
            if let second { Text(verbatim: second).font(.caption).monospacedDigit().foregroundStyle(.secondary) }
        }
        .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
}

private struct RoutePage: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var notes: [RouteNote] = []
    @State private var isSearching = false
    @State private var isShowingFormats = false
    @FocusState private var isTyping: Bool

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                TextField("plan_route_prompt", text: $text, axis: .vertical)
                    .font(.body.monospaced()).lineLimit(2...6).autocorrectionDisabled().textInputAutocapitalization(.characters)
                    .focused($isTyping).accessibilityIdentifier("route-text")
                Button("plan_apply", systemImage: "arrow.down.doc") {
                    notes = model.applyRoute(text)
                    isTyping = false
                }
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).accessibilityIdentifier("route-apply")
                ForEach(notes, id: \.self) { note in
                    Notice(text: L("routenote_\(note.kind.rawValue)", note.token), symbol: note.kind == .airwayAsDirect || note.kind == .procedureSkipped ? "info.circle" : "exclamationmark.triangle.fill",
                           color: note.kind == .airwayAsDirect || note.kind == .procedureSkipped ? Ink.muted : Ink.caution)
                }
            } header: {
                HStack {
                    Text("plan_route_text")
                    Spacer()
                    Button("plan_formats", systemImage: "questionmark.circle") { isShowingFormats = true }.labelStyle(.iconOnly).font(.body)
                }
            }
            Section("plan_waypoints") {
                ForEach(Array(model.plan.waypoints.enumerated()), id: \.element.id) { i, w in
                    NavigationLink { WaypointDetail(waypoint: w) } label: { WaypointRow(waypoint: w, detail: role(i)) }
                        .swipeActions(edge: .leading) { Button("action_direct", systemImage: "arrow.turn.up.right") { model.directTo(w) }.tint(Ink.route) }
                }
                .onDelete { model.plan.waypoints.remove(atOffsets: $0) }
                .onMove { model.plan.waypoints.move(fromOffsets: $0, toOffset: $1) }
                Button("plan_add_waypoint", systemImage: "plus") { isSearching = true }
                if model.plan.waypoints.count > 1 {
                    Button("plan_reverse", systemImage: "arrow.up.arrow.down") { model.plan.waypoints.reverse() }
                    Button("plan_clear", systemImage: "trash", role: .destructive) { model.plan.waypoints = [] }
                }
            }
            if let problem = model.problem, problem != .tooFewWaypoints { Section { ProblemRow(problem: problem) } }
            let missing = model.missingCountries
            if !missing.isEmpty {
                Section {
                    NavigationLink { DownloadsScreen() } label: {
                        Notice(text: L("plan_missing_data", missing.map(\.name).joined(separator: ", ")), symbol: "arrow.down.circle", color: Ink.touch)
                    }
                }
            }
            Section("plan_flight") {
                Picker("plan_aircraft", selection: Binding(get: { model.currentAircraft?.id }, set: { model.selectedAircraftID = $0 })) {
                    if model.aircraft.isEmpty { Text("plan_no_aircraft").tag(UUID?.none) }
                    ForEach(model.aircraft) { Text(verbatim: $0.identity.registration).tag(Optional($0.id)) }
                }
                DatePicker("plan_departure", selection: $model.plan.departureTime)
                ValueRow(title: "plan_departure_utc", value: Fmt.utc(model.plan.departureTime))
                NumberField(title: "plan_altitude", unit: "ft", value: $model.plan.cruiseAltitudeFt)
                NumberField(title: "plan_tas", unit: "kt", value: Binding(get: { model.plan.cruiseTas ?? model.currentAircraft?.performance.cruiseTas ?? 0 }, set: {
                    model.plan.cruiseTas = $0 > 0 && $0 != model.currentAircraft?.performance.cruiseTas ? $0 : nil }))
                NumberField(title: "plan_wind_from", unit: "°T", value: $model.plan.windFrom)
                NumberField(title: "plan_wind_speed", unit: "kt", value: $model.plan.windSpeed)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear { text = RouteParser.text(for: model.plan) }
        .onChange(of: model.plan.waypoints) { if !isTyping && !notes.contains(where: { $0.kind == .unknown }) { text = RouteParser.text(for: model.plan) } }
        .toolbar { ToolbarItem(placement: .topBarTrailing) { EditButton() } }
        .sheet(isPresented: $isSearching) { WaypointSearch(title: "plan_add_waypoint") { model.append($0); isSearching = false } }
        .sheet(isPresented: $isShowingFormats) { RouteFormats { text = $0; isShowingFormats = false } }
    }

    private func role(_ i: Int) -> String? {
        i == 0 ? L("plan_from") : i == model.plan.waypoints.count - 1 ? L("plan_to") : nil
    }
}

struct ProblemRow: View {
    @Environment(AppModel.self) private var model
    let problem: PlanProblem
    @State private var isAdding = false
    var body: some View {
        switch problem {
        case .tooFewWaypoints: Notice(text: L("problem_waypoints"), symbol: "point.topleft.down.to.point.bottomright.curvepath", color: Ink.muted)
        case .noSpeed:
            Button { isAdding = true } label: { Notice(text: L("problem_aircraft"), symbol: "airplane", color: Ink.touch) }
                .sheet(isPresented: $isAdding) { AircraftEditor(aircraft: model.currentAircraft ?? Aircraft()) }
        case .windTooStrong(let ident): Notice(text: L("problem_wind", ident), symbol: "wind", color: Ink.warning)
        case .aboveCeiling: Notice(text: L("problem_ceiling"), symbol: "arrow.up.to.line", color: Ink.warning)
        }
    }
}

private struct WaypointDetail: View {
    let waypoint: Waypoint
    var body: some View { if waypoint.kind == .airport { AirportScreen(waypoint: waypoint) } else { NavaidScreen(waypoint: waypoint) } }
}

private struct RouteFormats: View {
    @Environment(\.dismiss) private var dismiss
    let onPick: (String) -> Void
    private let examples: [(LocalizedStringKey, String)] = [
        ("format_waypoints", "EDDL DKB MUN KFT LTAI"), ("format_round", "EDDL DOM WRB EDDL"), ("format_dct", "EDDL DCT DKB DCT MUN DCT EDDL"),
        ("format_airway", "EDDL DKB UL607 MUN LTAI"), ("format_decimal", "EDDL N51.35/E8.65 N50.25/E11.0 EDDL"),
        ("format_icao", "EDDL 5121N00839E 50N011E EDDL"), ("format_radial", "EDDL DKB090025 EDDL"), ("format_level", "N0110A045 EDDL DKB MUN"),
        ("format_runway", "EDDL/23L DKB LTAI/36C"), ("format_comma", "eddl, dkb, mun, ltai"),
    ]
    var body: some View {
        NavigationStack {
            List(examples, id: \.1) { title, example in
                Button { onPick(example) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.subheadline).foregroundStyle(Ink.muted)
                        Text(verbatim: example).font(.body.monospaced()).foregroundStyle(Ink.text)
                    }.frame(minHeight: 48)
                }
            }
            .navigationTitle("plan_formats").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("common_done") { dismiss() } }
        }.presentationDetents([.medium, .large])
    }
}

private struct LegsPage: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let r = model.result {
            List {
                ForEach(Array(r.legs.enumerated()), id: \.offset) { i, leg in
                    Section {
                        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                            GridRow { cell("DIST", Fmt.distance(leg.distance) + " NM"); cell("TC", Fmt.course(leg.trueCourse)); cell("MC", Fmt.course(leg.magneticCourse)) }
                            GridRow { cell("WCA", (leg.windCorrection > 0 ? "+" : "") + Fmt.number(leg.windCorrection) + "°"); cell("MH", Fmt.course(leg.magneticHeading)); cell("GS", Fmt.number(leg.groundSpeed) + " kt") }
                            GridRow {
                                cell("ETE", Fmt.duration(minutes: leg.minutes) + " h")
                                cell("ETA", Fmt.utc(model.plan.departureTime.addingTimeInterval(leg.endMinute * 60)))
                                cell("FUEL", Fmt.fuel(leg.fuel, model.currentAircraft?.fuel.unit ?? .liters))
                            }
                        }.padding(.vertical, 4)
                    } header: {
                        Text(verbatim: leg.from.ident + " → " + leg.to.ident).font(.headline).foregroundStyle(model.navigator.target == i + 1 ? Ink.route : Ink.text)
                    }
                }
            }
        } else { ContentUnavailableView { Label("plan_empty", systemImage: "point.topleft.down.to.point.bottomright.curvepath") } description: { Text("plan_empty_detail") } }
    }
    private func cell(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(verbatim: value).font(.body.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}

private struct FuelPage: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        if let r = model.result, let a = model.currentAircraft {
            let unit = a.fuel.unit
            Form {
                Section {
                    NumberField(title: "fuel_block", unit: unit.rawValue, value: $model.plan.blockFuel, digits: 1)
                    Button("fuel_fill", systemImage: "fuelpump") { model.plan.blockFuel = a.fuel.usable }
                    if model.plan.blockFuel > a.fuel.usable {
                        Notice(text: L("fuel_over_capacity", Fmt.fuel(a.fuel.usable, unit)), symbol: "exclamationmark.triangle.fill", color: Ink.warning)
                    }
                    if model.plan.blockFuel == 0 { Notice(text: L("fuel_enter_block"), symbol: "info.circle", color: Ink.muted) }
                    else if r.isFuelSufficient { Notice(text: L("fuel_ok", Fmt.fuel(r.margin, unit)), symbol: "checkmark.circle.fill", color: Ink.ok) }
                    else { Notice(text: L("fuel_short", Fmt.fuel(-r.margin, unit)), symbol: "exclamationmark.triangle.fill", color: Ink.warning) }
                }
                if model.plan.blockFuel > 0 { Section("fuel_profile") { chart(r, unit).frame(height: 190).padding(.vertical, 6) } }
                Section("fuel_breakdown") {
                    ForEach(r.phases, id: \.kind) { p in
                        ValueRow(name: L("phase_\(p.kind.rawValue)"),
                                 value: (p.kind == .taxi ? "" : Fmt.duration(minutes: p.minutes) + " h   ") + Fmt.fuel(p.fuel, unit))
                    }
                    ValueRow(title: "fuel_used", value: Fmt.fuel(r.used, unit))
                    ValueRow(title: "fuel_reserve", value: Fmt.duration(minutes: a.fuel.reserveMinutes) + " h   " + Fmt.fuel(r.reserve, unit))
                    ValueRow(title: "fuel_required", value: Fmt.fuel(r.required, unit))
                }
                if model.plan.blockFuel > 0 {
                    Section {
                        ValueRow(title: "fuel_landing", value: Fmt.fuel(r.landing, unit), tint: r.isFuelSufficient ? Ink.ok : Ink.warning)
                        ValueRow(title: "fuel_endurance", value: Fmt.duration(minutes: r.enduranceMinutes) + " h")
                    }
                }
            }
        } else if let problem = model.problem { List { ProblemRow(problem: problem) } }
    }

    private func chart(_ r: PlanResult, _ unit: FuelUnit) -> some View {
        Chart {
            ForEach(r.profile, id: \.minute) { p in
                AreaMark(x: .value("ETE", p.minute), y: .value("Fuel", max(0, p.fuel))).foregroundStyle(Ink.touch.opacity(0.18))
                LineMark(x: .value("ETE", p.minute), y: .value("Fuel", max(0, p.fuel))).foregroundStyle(Ink.touch).lineStyle(StrokeStyle(lineWidth: 3))
            }
            RuleMark(y: .value("Reserve", r.reserve)).foregroundStyle(Ink.caution).lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 4]))
                .annotation(position: .top, alignment: .leading) { Text("fuel_reserve").font(.caption.weight(.semibold)).foregroundStyle(Ink.caution) }
        }
        .chartXScale(domain: 0...max(1, r.minutes))
        .chartXAxis { AxisMarks(preset: .aligned) { v in AxisGridLine(); AxisValueLabel { if let m = v.as(Double.self) { Text(verbatim: Fmt.duration(minutes: m)) } } } }
        .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let f = v.as(Double.self) { Text(verbatim: Fmt.number(f) + " " + unit.rawValue) } } } }
    }
}

private struct SavedPlans: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var isNaming = false
    var body: some View {
        NavigationStack {
            List {
                Button("plan_save_current", systemImage: "square.and.arrow.down") { name = model.plan.title; isNaming = true }.disabled(model.plan.waypoints.isEmpty)
                Section("plan_saved") {
                    ForEach(model.savedPlans) { p in
                        Button {
                            var copy = p
                            copy.departureTime = AppModel.nextQuarterHour
                            model.plan = copy
                            dismiss()
                        } label: {
                            VStack(alignment: .leading) {
                                Text(verbatim: p.title).font(.headline).foregroundStyle(Ink.text)
                                Text(verbatim: p.waypoints.map(\.ident).joined(separator: " ")).font(.subheadline).foregroundStyle(Ink.muted).lineLimit(2)
                            }
                        }
                    }
                    .onDelete { model.savedPlans.remove(atOffsets: $0) }
                    if model.savedPlans.isEmpty { Text("plan_none_saved").foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("plan_saved").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("common_done") { dismiss() } }
            .alert("plan_save_current", isPresented: $isNaming) {
                TextField("common_name", text: $name)
                Button("common_cancel", role: .cancel) {}
                Button("common_save") {
                    var p = model.plan
                    p.id = UUID()
                    p.name = name
                    model.savedPlans.insert(p, at: 0)
                }
            }
        }
    }
}
