import FlightCore
import SwiftUI
import UniformTypeIdentifiers

struct AircraftDocument: FileDocument {
    static let readableContentTypes = [UTType.json]
    var data: Data
    init(_ a: Aircraft, _ language: AircraftLanguage) { data = (try? AircraftFile.export(a, language: language)) ?? Data() }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

extension ImportIssue {
    var message: String {
        switch kind {
        case .unreadable: L("import_unreadable")
        case .unsupportedVersion(let v): L("import_version", v, "\(Aircraft.schemaVersion)")
        case .missing: L("import_missing", path)
        case .wrongType(let expected, let found): L("import_type", path, L("expected_\(expected.rawValue)"), found)
        case .outOfRange(let min, let max): L("import_range", path, Fmt.number(min, min.rounded() == min ? 0 : 1), Fmt.number(max))
        case .tooFew(let minimum): L("import_too_few", path, "\(minimum)")
        case .notAllowed(let options): L("import_options", path, options.joined(separator: ", "))
        }
    }
}

struct AircraftList: View {
    @Environment(AppModel.self) private var model
    @State private var editing: Aircraft?
    @State private var isImporting = false
    @State private var exporting: Aircraft?
    @State private var language = AircraftLanguage.app
    @State private var issues: [ImportIssue] = []
    @State private var isShowingFormat = false

    var body: some View {
        CardPage {
            CardGrid(minimum: 380) { ForEach(model.aircraft) { card($0) } }
        }
        .overlay {
            if model.aircraft.isEmpty {
                ContentUnavailableView { Label("ac_empty", systemImage: "airplane") } description: { Text("ac_empty_detail") } actions: {
                    Button("ac_add") { editing = Aircraft() }.glassButton(prominent: true)
                    Button("ac_import") { isImporting = true }.glassButton()
                }
            }
        }
        .navigationTitle("more_aircraft").navigationBarTitleDisplayMode(.inline)
        .task {
            guard let name = Demo.sheet else { return }
            try? await Task.sleep(for: .seconds(2))
            if name == "editor" { editing = model.currentAircraft }
            if name == "format" { isShowingFormat = true }
        }
        .toolbar {
            Button("json_title", systemImage: "questionmark.circle") { isShowingFormat = true }
            Button("ac_import", systemImage: "square.and.arrow.down") { isImporting = true }
            Button("ac_add", systemImage: "plus") { editing = Aircraft() }
        }
        .sheet(isPresented: $isShowingFormat) { AircraftFormatHelp().glassSheet() }
        .sheet(item: $editing) { AircraftEditor(aircraft: $0).glassSheet() }
        .sheet(isPresented: Binding(get: { !issues.isEmpty }, set: { if !$0 { issues = [] } })) { ImportIssues(issues: issues).glassSheet() }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { load($0) }
        .fileExporter(isPresented: Binding(get: { exporting != nil }, set: { if !$0 { exporting = nil } }), document: exporting.map { AircraftDocument($0, language) }, contentType: .json,
                      defaultFilename: exporting?.identity.registration) { _ in exporting = nil }
    }

    private func card(_ a: Aircraft) -> some View {
        let isCurrent = model.currentAircraft?.id == a.id, flow = a.performance.cruise.flow, fuel = Units.now.fuelScale(a.fuel.unit)
        let hours = flow > 0 ? max(0, a.fuel.usable - a.fuel.taxi - flow * a.fuel.reserveMinutes / 60) / flow : 0
        return Card {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: a.identity.registration).font(.title.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6)
                    Text(verbatim: [a.identity.icaoType, a.identity.model].filter { !$0.isEmpty }.joined(separator: " · ")).foregroundStyle(Ink.muted).lineLimit(1)
                }
                Spacer()
                if isCurrent { Label("ac_selected", systemImage: "checkmark").font(.subheadline.weight(.semibold)).foregroundStyle(Ink.ok) }
            }
            HStack(alignment: .top, spacing: 28) {
                specs([("TAS", Fmt.speed(a.performance.cruiseTas)), ("FUEL", Fmt.fuel(a.fuel.usable, a.fuel.unit)), ("FLOW", Fmt.number(fuel.show(flow), 1) + " " + fuel.symbol + "/h")])
                specs([("RANGE", Fmt.dist(hours * a.performance.cruiseTas)), ("ENDUR", Fmt.duration(minutes: hours * 60) + " h"),
                       ("CEIL", a.performance.ceilingFt > 0 ? Fmt.altitude(a.performance.ceilingFt) : "–")])
            }
            Text("ac_range_note").font(.footnote).foregroundStyle(Ink.muted)
            HStack(spacing: 12) {
                if !isCurrent {
                    Button { model.selectedAircraftID = a.id } label: { Text("ac_select").lineLimit(1).frame(maxWidth: .infinity, minHeight: 32) }.glassButton(prominent: true)
                }
                Button { editing = a } label: { Text("ac_edit").lineLimit(1).frame(maxWidth: .infinity, minHeight: 32) }.glassButton().accessibilityIdentifier("aircraft-edit")
                Menu {
                    ForEach(AircraftLanguage.allCases, id: \.self) { l in
                        Button { language = l; exporting = a } label: { Label(L("ac_export_\(l.rawValue)"), systemImage: "square.and.arrow.up") }
                    }
                    Button("common_delete", systemImage: "trash", role: .destructive) { model.aircraft.removeAll { $0.id == a.id } }
                } label: { Image(systemName: "ellipsis").font(.title3.weight(.semibold)).frame(width: 34, height: 32) }
                    .glassButton().accessibilityLabel(Text("ac_more"))
            }.controlSize(.large)
        }
    }

    /// Rows like in the data table of a flight manual.
    private func specs(_ rows: [(String, String)]) -> some View {
        VStack(spacing: 0) {
            ForEach(rows, id: \.0) { label, value in
                Divider()
                HStack {
                    Text(verbatim: label).font(.subheadline).foregroundStyle(Ink.muted)
                    Spacer(minLength: 8)
                    Text(verbatim: value).fontWeight(.semibold).monospacedDigit()
                }.lineLimit(1).minimumScaleFactor(0.7).frame(minHeight: 40).accessibilityElement(children: .combine)
            }
        }
    }

    private func load(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do { editing = try AircraftFile.parse(try Data(contentsOf: url)) }
        catch let e as AircraftImportError { issues = e.issues }
        catch { issues = [ImportIssue.unreadableFile] }
    }
}

private struct ImportIssues: View {
    @Environment(\.dismiss) private var dismiss
    let issues: [ImportIssue]
    var body: some View {
        NavigationStack {
            List {
                Section { ForEach(issues, id: \.self) { Notice(text: $0.message, symbol: "exclamationmark.triangle.fill", color: Ink.caution) } } header: { Text("import_failed") } footer: { Text("import_help") }.glassRows()
            }
            .glassPage()
            .navigationTitle("ac_import").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("common_done") { dismiss() } }
        }
    }
}

/// Weighing data. The section stays short until the pilot wants it.
private struct BalanceFields: View {
    @Binding var balance: WeightBalance?
    var body: some View {
        Section {
            Toggle("wb_use", isOn: Binding(get: { balance != nil }, set: { balance = $0 ? WeightBalance() : nil }))
            if let b = Binding($balance) {
                let mass = b.wrappedValue.massUnit.label, arm = b.wrappedValue.armUnit.lowercased()
                Picker("wb_mass_unit", selection: b.massUnit) { ForEach(MassUnit.allCases, id: \.self) { Text(verbatim: $0.label) } }
                Picker("wb_arm_unit", selection: b.armUnit) { ForEach(WeightBalance.armUnits, id: \.self) { Text(verbatim: $0.lowercased()) } }
                NumberField(title: "wb_empty_mass", unit: mass, value: b.emptyMass, digits: 1)
                NumberField(title: "wb_empty_arm", unit: arm, value: b.emptyArm, digits: 3)
                NumberField(title: "wb_max_takeoff", unit: mass, value: b.maxTakeoffMass, digits: 1)
                NumberField(title: "wb_max_landing", unit: mass, value: b.maxLandingMass, digits: 1)
                NumberField(title: "wb_fuel_arm", unit: arm, value: b.fuelArm, digits: 3)
                NumberField(title: "wb_density", unit: "kg/L", value: b.fuelDensity, digits: 2)
            }
        } header: { Text("wb_title") } footer: { if balance?.isComplete == false { Text("wb_incomplete") } }
        if let b = Binding($balance) {
            let mass = b.wrappedValue.massUnit.label, arm = b.wrappedValue.armUnit.lowercased()
            Section {
                ForEach(b.stations) { $s in
                    HStack(spacing: 14) {
                        TextField("common_name", text: $s.name)
                        number(L("wb_arm"), arm, $s.arm)
                        number(L("wb_maximum"), mass, $s.maximum)
                    }
                }.onDelete { b.wrappedValue.stations.remove(atOffsets: $0) }
                Button("wb_add_station", systemImage: "plus") { b.wrappedValue.stations.append(.init()) }
            } header: { Text("wb_stations") } footer: { Text("wb_stations_help") }
            Section {
                ForEach(b.envelope) { $c in
                    HStack(spacing: 14) { number(L("wb_arm"), arm, $c.arm); number(L("wb_mass"), mass, $c.mass) }
                }.onDelete { b.wrappedValue.envelope.remove(atOffsets: $0) }
                Button("wb_add_corner", systemImage: "plus") { b.wrappedValue.envelope.append(.init()) }
            } header: { Text("wb_envelope") } footer: { Text("wb_envelope_help") }
        }
    }

    private func number(_ title: String, _ unit: String, _ value: Binding<Double>) -> some View {
        HStack(spacing: 6) {
            Text(verbatim: title).font(.subheadline).foregroundStyle(Ink.muted)
            TextField(title, value: value, format: .number.precision(.fractionLength(0...3)))
                .keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing).monospacedDigit()
            Text(verbatim: unit).font(.subheadline).foregroundStyle(Ink.muted)
        }.frame(maxWidth: .infinity)
    }
}

struct AircraftEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var aircraft: Aircraft
    @State private var isConfirmingDiscard = false
    @State private var original: Aircraft?
    @State private var isShowingFormat = false

    /// Fuel stays in the unit of the profile, which is chosen on this page.
    private var unit: String { aircraft.fuel.unit.rawValue }
    private var units: UnitSettings { Units.now }
    private var isComplete: Bool {
        let p = aircraft.performance
        return !aircraft.identity.registration.trimmingCharacters(in: .whitespaces).isEmpty && p.cruiseTas > 0 && p.climb.iasKt > 0 && p.climb.rateFpm > 0
            && p.descent.rateFpm > 0 && p.cruise.flow > 0 && aircraft.fuel.usable > 0 && aircraft.balance?.isComplete != false
    }

    var body: some View {
        NavigationStack {
            Form { Group {
                Section("ac_identity") {
                    TextRow(title: "ac_registration", text: $aircraft.identity.registration, capitals: true)
                    TextRow(title: "ac_icao_type", text: $aircraft.identity.icaoType, capitals: true)
                    TextRow(title: "ac_model", text: $aircraft.identity.model)
                    TextRow(title: "ac_colors", text: $aircraft.identity.colors)
                    Picker("ac_wake", selection: $aircraft.identity.wakeCategory) { ForEach(["L", "M", "H", "J"], id: \.self) { Text(verbatim: $0) } }
                    TextRow(title: "ac_home", text: $aircraft.identity.homeBase, capitals: true)
                    TextRow(title: "ac_owner", text: $aircraft.identity.owner)
                    TextRow(title: "ac_mode_s", text: $aircraft.identity.modeS, capitals: true)
                }
                Section {
                    NumberField(title: "ac_tas", scale: units.speed.scale, value: $aircraft.performance.cruiseTas)
                    NumberField(title: "ac_cruise_flow", unit: unit + "/h", value: $aircraft.performance.cruise.flow, digits: 1)
                    NumberField(title: "ac_ceiling", scale: units.altitude.scale, value: $aircraft.performance.ceilingFt)
                    NumberField(title: "ac_climb_ias", scale: units.speed.scale, value: $aircraft.performance.climb.iasKt)
                    NumberField(title: "ac_climb_rate", scale: units.verticalSpeed.scale, value: $aircraft.performance.climb.rateFpm)
                    NumberField(title: "ac_climb_flow", unit: unit + "/h", value: $aircraft.performance.climb.flow, digits: 1)
                    NumberField(title: "ac_descent_rate", scale: units.verticalSpeed.scale, value: $aircraft.performance.descent.rateFpm)
                    NumberField(title: "ac_descent_flow", unit: unit + "/h", value: $aircraft.performance.descent.flow, digits: 1)
                } header: { Text("ac_performance") } footer: { if !isComplete { Text("ac_required") } }
                Section("ac_fuel") {
                    TextRow(title: "ac_fuel_grade", text: $aircraft.fuel.grade)
                    Picker("ac_fuel_unit", selection: $aircraft.fuel.unit) { ForEach(FuelUnit.allCases, id: \.self) { Text(verbatim: $0.rawValue) } }.pickerStyle(.menu)
                    NumberField(title: "ac_fuel_usable", unit: unit, value: $aircraft.fuel.usable, digits: 1)
                    NumberField(title: "ac_fuel_taxi", unit: unit, value: $aircraft.fuel.taxi, digits: 1)
                    NumberField(title: "ac_fuel_reserve", unit: "min", value: $aircraft.fuel.reserveMinutes)
                }
                BalanceFields(balance: $aircraft.balance)
                Section("ac_equipment") {
                    TextRow(title: "ac_comnav", text: $aircraft.equipment.comNav, capitals: true)
                    TextRow(title: "ac_transponder", text: $aircraft.equipment.transponder, capitals: true)
                    TextRow(title: "ac_pbn", text: $aircraft.equipment.pbn, capitals: true)
                    TextRow(title: "ac_remarks", text: $aircraft.equipment.remarks)
                }
                Section("ac_radio") {
                    Toggle("ac_uhf", isOn: $aircraft.safety.radio.uhf)
                    Toggle("ac_vhf", isOn: $aircraft.safety.radio.vhf)
                    Toggle("ac_elt", isOn: $aircraft.safety.radio.elt)
                }
                Section("ac_survival") {
                    Toggle("ac_polar", isOn: $aircraft.safety.survival.polar)
                    Toggle("ac_desert", isOn: $aircraft.safety.survival.desert)
                    Toggle("ac_maritime", isOn: $aircraft.safety.survival.maritime)
                    Toggle("ac_jungle", isOn: $aircraft.safety.survival.jungle)
                }
                Section("ac_jackets") {
                    Toggle("ac_carried", isOn: $aircraft.safety.jackets.carried)
                    if aircraft.safety.jackets.carried {
                        Toggle("ac_light", isOn: $aircraft.safety.jackets.light)
                        Toggle("ac_fluorescein", isOn: $aircraft.safety.jackets.fluorescein)
                        Toggle("ac_uhf", isOn: $aircraft.safety.jackets.uhf)
                        Toggle("ac_vhf", isOn: $aircraft.safety.jackets.vhf)
                    }
                }
                Section("ac_dinghies") {
                    Stepper(value: $aircraft.safety.dinghies.count, in: 0...99) { ValueRow(title: "ac_count", value: "\(aircraft.safety.dinghies.count)") }
                    if aircraft.safety.dinghies.count > 0 {
                        Stepper(value: $aircraft.safety.dinghies.seats, in: 0...999) { ValueRow(title: "ac_seats", value: "\(aircraft.safety.dinghies.seats)") }
                        Toggle("ac_covered", isOn: $aircraft.safety.dinghies.covered)
                        TextRow(title: "ac_color", text: $aircraft.safety.dinghies.color)
                    }
                }
                Section("ac_other") {
                    Toggle("ac_extinguisher", isOn: $aircraft.safety.other.extinguisher)
                    Toggle("ac_first_aid", isOn: $aircraft.safety.other.firstAid)
                    Toggle("ac_oxygen", isOn: $aircraft.safety.other.oxygen)
                    Toggle("ac_parachute", isOn: $aircraft.safety.other.parachute)
                }
            }.glassRows() }
            .readableWidth()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(aircraft.identity.registration.isEmpty ? L("ac_new") : aircraft.identity.registration).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("common_cancel") { if original == aircraft { dismiss() } else { isConfirmingDiscard = true } } }
                ToolbarItem(placement: .topBarTrailing) { Button("json_title", systemImage: "questionmark.circle") { isShowingFormat = true } }
                ToolbarItem(placement: .confirmationAction) { Button("common_save") { model.save(aircraft); dismiss() }.disabled(!isComplete) }
            }
            .sheet(isPresented: $isShowingFormat) { AircraftFormatHelp().glassSheet() }
            .confirmationDialog("ac_discard_question", isPresented: $isConfirmingDiscard, titleVisibility: .visible) { Button("ac_discard", role: .destructive) { dismiss() } }
            .interactiveDismissDisabled(original != nil && original != aircraft)
            .onAppear { if original == nil { original = aircraft } }
        }
    }
}
