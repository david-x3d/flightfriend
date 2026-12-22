import Charts
import FlightCore
import SwiftUI

struct PlanScreen: View {
    @Environment(AppModel.self) private var model
    @State private var page = Page.route
    @State private var isShowingSaved = false
    enum Page: String, CaseIterable, Identifiable { case route, legs, fuel, balance; var id: String { rawValue } }

    var body: some View {
        NavigationStack {
            Group {
                switch page {
                case .route: RoutePage()
                case .legs: LegsPage()
                case .fuel: FuelPage()
                case .balance: BalancePage()
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 10) {
                    PageBar(page: $page).frame(maxWidth: 620)
                }
                .padding(.horizontal, 16).padding(.vertical, 8).frame(maxWidth: .infinity)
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
            .sheet(isPresented: $isShowingSaved) { SavedPlans().glassSheet() }
            .onAppear { if let p = UserDefaults.standard.string(forKey: "page").flatMap(Page.init(rawValue:)), Demo.isOn { page = p } }
        }
    }
}

/// Looks like the tab bar above it. The system's segmented control is a lighter gray.
private struct PageBar: View {
    @Binding var page: PlanScreen.Page
    var body: some View {
        HStack(spacing: 4) {
            ForEach(PlanScreen.Page.allCases) { p in
                Button { withAnimation(.snappy) { page = p } } label: {
                    Text(verbatim: L("planpage_\(p.rawValue)")).font(.body.weight(p == page ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(Ink.text).frame(maxWidth: .infinity, minHeight: 44)
                        .background(.white.opacity(p == page ? 0.16 : 0), in: .capsule).contentShape(.capsule)
                }
                .buttonStyle(.plain).accessibilityAddTraits(p == page ? .isSelected : [])
            }
        }
        .padding(4).glass(.capsule)
    }
}

/// Route at a glance with distance, ETE, ETA and fuel.
private struct RouteHero: View {
    @Environment(AppModel.self) private var model
    let result: PlanResult
    var body: some View {
        let eta = model.plan.departureTime.addingTimeInterval(result.minutes * 60), unit = model.currentAircraft?.fuel.unit ?? .liters
        Card {
            RouteStrip(result: result)
            HStack(alignment: .top, spacing: 10) {
                Stat(label: "DIST", value: Fmt.dist(result.distance))
                Stat(label: "ETE", value: Fmt.duration(minutes: result.minutes) + " h")
                VStack(alignment: .leading, spacing: 1) {
                    Stat(label: "ETA", value: Fmt.utc(eta))
                    Text(verbatim: Fmt.local(eta) + " LT").font(.caption).monospacedDigit().foregroundStyle(Ink.muted)
                }
                Stat(label: "FUEL", value: Fmt.fuel(result.used, unit), tint: model.plan.blockFuel > 0 ? result.isFuelSufficient ? Ink.ok : Ink.warning : Ink.text)
            }
        }
    }
}

private struct RoutePage: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var notes: [RouteNote] = []
    @State private var toast: Toast?
    @State private var isSearching = false
    @State private var isShowingFormats = false
    @FocusState private var isTyping: Bool

    var body: some View {
        @Bindable var model = model
        Form {
            if let r = model.result {
                Section {
                    VStack(spacing: 16) {
                        RouteHero(result: r)
                        if ProfileCard.isUseful(r) { ProfileCard(result: r) }
                    }
                }
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            Group {
            Section {
                TextField("plan_route_prompt", text: $text, axis: .vertical)
                    .font(.body.monospaced()).lineLimit(2...6).autocorrectionDisabled().textInputAutocapitalization(.characters)
                    .focused($isTyping).accessibilityIdentifier("route-text")
                Button("plan_apply", systemImage: "arrow.down.doc") {
                    let route = model.applyRoute(text), missing = route.notes.filter { $0.kind == .unknown || $0.kind == .invalidRadial }
                    notes = route.notes
                    isTyping = false
                    if route.waypoints.isEmpty { toast = Toast(text: L("plan_not_applied"), symbol: "xmark.circle.fill", color: Ink.warning) }
                    else if missing.isEmpty { toast = Toast(text: L("plan_applied")) }
                    else { toast = Toast(text: L("plan_partly_applied", missing.map(\.token).joined(separator: ", ")), symbol: "exclamationmark.triangle.fill", color: Ink.caution) }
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
                NumberField(title: "plan_altitude", scale: Units.now.altitude.scale, value: $model.plan.cruiseAltitudeFt)
                NumberField(title: "plan_tas", scale: Units.now.speed.scale, value: Binding(get: { model.plan.cruiseTas ?? model.currentAircraft?.performance.cruiseTas ?? 0 }, set: {
                    model.plan.cruiseTas = $0 > 0 && $0 != model.currentAircraft?.performance.cruiseTas ? $0 : nil }))
                NumberField(title: "plan_wind_from", unit: "°T", value: $model.plan.windFrom)
                NumberField(title: "plan_wind_speed", scale: Units.now.wind.scale, value: $model.plan.windSpeed)
            }
            }.glassRows()
        }
        .readableWidth()
        .scrollDismissesKeyboard(.interactively)
        .toast($toast)
        .onAppear { text = RouteParser.text(for: model.plan) }
        .onChange(of: model.plan.waypoints) { if !isTyping && !notes.contains(where: { $0.kind == .unknown }) { text = RouteParser.text(for: model.plan) } }
        .toolbar { ToolbarItem(placement: .topBarTrailing) { EditButton() } }
        .sheet(isPresented: $isSearching) { WaypointSearch(title: "plan_add_waypoint") { model.append($0); isSearching = false }.glassSheet() }
        .sheet(isPresented: $isShowingFormats) { RouteFormats { text = $0; isShowingFormats = false }.glassSheet() }
    }

    private func role(_ i: Int) -> String? {
        if i == 0 { return L("plan_from") }
        guard let legs = model.result?.legs, legs.indices.contains(i - 1) else { return nil }
        return Fmt.course(legs[i - 1].magneticCourse) + " · " + Fmt.dist(legs[i - 1].distance)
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
                .sheet(isPresented: $isAdding) { AircraftEditor(aircraft: model.currentAircraft ?? Aircraft()).glassSheet() }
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
                }.glassRows()
            }
            .glassPage()
            .navigationTitle("plan_formats").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("common_done") { dismiss() } }
        }
    }
}

private struct LegsPage: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let r = model.result {
            CardPage {
                RouteHero(result: r)
                CardGrid(minimum: 400) {
                    ForEach(Array(r.legs.enumerated()), id: \.offset) { i, leg in card(leg, isActive: model.navigator.target == i + 1) }
                }
            }
        } else {
            ContentUnavailableView { Label("plan_empty", systemImage: "point.topleft.down.to.point.bottomright.curvepath") } description: { Text("plan_empty_detail") }.glassPage()
        }
    }

    private func card(_ leg: PlannedLeg, isActive: Bool) -> some View {
        Card(highlight: isActive ? Ink.route : nil) {
            HStack {
                Text(verbatim: leg.from.ident + " → " + leg.to.ident).font(.title3.weight(.bold)).foregroundStyle(isActive ? Ink.route : Ink.text)
                Spacer()
                Text(verbatim: Fmt.dist(leg.distance)).font(.headline).monospacedDigit().foregroundStyle(Ink.muted)
            }
            HStack(spacing: 18) {
                HeadingDial(heading: leg.magneticHeading, color: isActive ? Ink.route : Ink.touch)
                Grid(horizontalSpacing: 10, verticalSpacing: 12) {
                    GridRow {
                        Stat(label: "MC", value: Fmt.course(leg.magneticCourse))
                        Stat(label: "TC", value: Fmt.course(leg.trueCourse))
                        Stat(label: "WCA", value: (leg.windCorrection >= 0.5 ? "+" : "") + Fmt.number(leg.windCorrection) + "°")
                    }
                    GridRow {
                        Stat(label: "GS", value: Fmt.speed(leg.groundSpeed))
                        Stat(label: "ETE", value: Fmt.duration(minutes: leg.minutes) + " h")
                        Stat(label: "FUEL", value: Fmt.fuel(leg.fuel, model.currentAircraft?.fuel.unit ?? .liters))
                    }
                }
            }
            HStack {
                Label { Text(verbatim: "ETA " + Fmt.utc(model.plan.departureTime.addingTimeInterval(leg.endMinute * 60))) } icon: { Image(systemName: "clock") }
                Spacer()
                Text(verbatim: leg.to.name).lineLimit(1)
            }.font(.subheadline).monospacedDigit().foregroundStyle(Ink.muted)
        }
    }
}

private struct FuelPage: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        if let r = model.result, let a = model.currentAircraft {
            let unit = a.fuel.unit
            CardPage {
                Card(highlight: model.plan.blockFuel > 0 && !r.isFuelSufficient ? Ink.warning : nil) {
                    NumberField(title: "fuel_block", scale: Units.now.fuelScale(unit), value: $model.plan.blockFuel, digits: 1).font(.title3.weight(.semibold)).frame(minHeight: 44)
                    if model.plan.blockFuel > 0 {
                        TankBar(result: r, block: model.plan.blockFuel, capacity: a.fuel.usable)
                        HStack(alignment: .top) {
                            ColorKey(title: "fuel_used", value: Fmt.fuel(r.used, unit), color: Ink.data)
                            ColorKey(title: "fuel_reserve", value: Fmt.fuel(r.reserve, unit), color: r.isFuelSufficient ? Ink.caution : Ink.warning)
                            ColorKey(title: "fuel_spare", value: Fmt.fuel(max(0, r.margin), unit), color: Ink.ok)
                        }
                    }
                    status(r, a)
                    HStack(spacing: 12) {
                        step(-5, "minus", unit); step(5, "plus", unit)
                        Button { model.plan.blockFuel = a.fuel.usable } label: { Label("fuel_fill", systemImage: "fuelpump.fill").lineLimit(1).frame(maxWidth: .infinity, minHeight: 32) }.glassButton()
                    }.controlSize(.large)
                }
                if model.plan.blockFuel > 0 {
                    Card {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("fuel_landing").font(.subheadline).foregroundStyle(Ink.muted)
                                Text(verbatim: Fmt.fuel(r.landing, unit)).font(.title.weight(.bold)).monospacedDigit().foregroundStyle(r.isFuelSufficient ? Ink.ok : Ink.warning)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("fuel_endurance").font(.subheadline).foregroundStyle(Ink.muted)
                                Text(verbatim: Fmt.duration(minutes: r.enduranceMinutes) + " h").font(.title.weight(.bold)).monospacedDigit()
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                CardGrid {
                    if model.plan.blockFuel > 0 { Card(title: "fuel_profile", symbol: "chart.line.downtrend.xyaxis") { chart(r, unit).frame(height: 230) } }
                    Card(title: "fuel_breakdown", symbol: "list.bullet") {
                        ForEach(r.phases, id: \.kind) { p in
                            ValueRow(name: L("phase_\(p.kind.rawValue)"),
                                     value: (p.kind == .taxi ? "" : Fmt.duration(minutes: p.minutes) + " h   ") + Fmt.fuel(p.fuel, unit))
                        }
                        ValueRow(title: "fuel_reserve", value: Fmt.duration(minutes: a.fuel.reserveMinutes) + " h   " + Fmt.fuel(r.reserve, unit))
                        Divider()
                        ValueRow(title: "fuel_required", value: Fmt.fuel(r.required, unit))
                    }
                }
            }
        } else { List { Group { if let problem = model.problem { ProblemRow(problem: problem) } }.glassRows() }.readableWidth() }
    }

    private func step(_ amount: Double, _ symbol: String, _ unit: FuelUnit) -> some View {
        let scale = Units.now.fuelScale(unit)
        return Button { model.plan.blockFuel = max(0, model.plan.blockFuel + scale.base(amount)) } label: { Image(systemName: symbol).font(.title3.weight(.semibold)).frame(width: 34, height: 32) }
            .glassButton().buttonRepeatBehavior(.enabled).accessibilityLabel(Text(verbatim: (amount > 0 ? "+" : "") + Fmt.number(amount) + " " + scale.symbol))
    }

    @ViewBuilder private func status(_ r: PlanResult, _ a: Aircraft) -> some View {
        let unit = a.fuel.unit
        if model.plan.blockFuel > a.fuel.usable {
            Notice(text: L("fuel_over_capacity", Fmt.fuel(a.fuel.usable, unit)), symbol: "exclamationmark.triangle.fill", color: Ink.warning)
        }
        if model.plan.blockFuel == 0 { Notice(text: L("fuel_enter_block"), symbol: "info.circle", color: Ink.muted) }
        else if r.isFuelSufficient { Notice(text: L("fuel_ok", Fmt.fuel(r.margin, unit)), symbol: "checkmark.circle.fill", color: Ink.ok) }
        else { Notice(text: L("fuel_short", Fmt.fuel(-r.margin, unit)), symbol: "exclamationmark.triangle.fill", color: Ink.warning) }
    }

    private func chart(_ r: PlanResult, _ unit: FuelUnit) -> some View {
        let scale = Units.now.fuelScale(unit)
        return Chart {
            ForEach(r.profile, id: \.minute) { p in
                AreaMark(x: .value("ETE", p.minute), y: .value("Fuel", scale.show(max(0, p.fuel)))).foregroundStyle(Ink.data.opacity(0.22))
                LineMark(x: .value("ETE", p.minute), y: .value("Fuel", scale.show(max(0, p.fuel)))).foregroundStyle(Ink.text).lineStyle(StrokeStyle(lineWidth: 2.5))
            }
            RuleMark(y: .value("Reserve", scale.show(r.reserve))).foregroundStyle(Ink.caution).lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 4]))
                .annotation(position: .top, alignment: .leading) { Text("fuel_reserve").font(.caption.weight(.semibold)).foregroundStyle(Ink.caution) }
        }
        .chartXScale(domain: 0...max(1, r.minutes))
        .chartXAxis { AxisMarks(preset: .aligned) { v in AxisGridLine(); AxisValueLabel { if let m = v.as(Double.self) { Text(verbatim: Fmt.duration(minutes: m)) } } } }
        .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let f = v.as(Double.self) { Text(verbatim: Fmt.number(f) + " " + scale.symbol) } } } }
    }
}

private struct SavedPlans: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var isNaming = false
    var body: some View {
        NavigationStack {
            List { Group {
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
            }.glassRows() }
            .glassPage()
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
