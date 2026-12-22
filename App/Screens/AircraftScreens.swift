import FlightCore
import SwiftUI
import UniformTypeIdentifiers

struct AircraftDocument: FileDocument {
    static let readableContentTypes = [UTType.json]
    var data: Data
    init(_ a: Aircraft) { data = (try? AircraftFile.export(a)) ?? Data() }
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
        case .notAllowed(let options): L("import_options", path, options.joined(separator: ", "))
        }
    }
}

struct AircraftList: View {
    @Environment(AppModel.self) private var model
    @State private var editing: Aircraft?
    @State private var isImporting = false
    @State private var exporting: Aircraft?
    @State private var issues: [ImportIssue] = []

    var body: some View {
        List {
            ForEach(model.aircraft) { a in
                HStack(spacing: 14) {
                    Button { model.selectedAircraftID = a.id } label: {
                        Image(systemName: model.currentAircraft?.id == a.id ? "checkmark.circle.fill" : "circle").font(.title2).frame(width: 44, height: 44)
                    }.buttonStyle(.borderless).accessibilityLabel(Text("ac_select")).accessibilityAddTraits(model.currentAircraft?.id == a.id ? .isSelected : [])
                    Button { editing = a } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: a.identity.registration).font(.headline).foregroundStyle(Ink.text)
                                Text(verbatim: [a.identity.icaoType, a.identity.model].filter { !$0.isEmpty }.joined(separator: " · ")).font(.subheadline).foregroundStyle(Ink.muted)
                            }
                            Spacer()
                            Text(verbatim: Fmt.number(a.performance.cruiseTas) + " kt").foregroundStyle(Ink.muted).monospacedDigit()
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Ink.muted)
                        }.contentShape(.rect)
                    }.buttonStyle(.borderless)
                }
                .swipeActions {
                    Button("common_delete", systemImage: "trash", role: .destructive) { model.aircraft.removeAll { $0.id == a.id } }
                    Button("ac_export", systemImage: "square.and.arrow.up") { exporting = a }.tint(Ink.touch)
                }
                .contextMenu { Button("ac_export", systemImage: "square.and.arrow.up") { exporting = a } }
            }
        }
        .overlay {
            if model.aircraft.isEmpty {
                ContentUnavailableView { Label("ac_empty", systemImage: "airplane") } description: { Text("ac_empty_detail") } actions: {
                    Button("ac_add") { editing = Aircraft() }.buttonStyle(.borderedProminent).foregroundStyle(Ink.bg)
                    Button("ac_import") { isImporting = true }
                }
            }
        }
        .readableWidth()
        .navigationTitle("more_aircraft").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("ac_import", systemImage: "square.and.arrow.down") { isImporting = true }
            Button("ac_add", systemImage: "plus") { editing = Aircraft() }
        }
        .sheet(item: $editing) { AircraftEditor(aircraft: $0) }
        .sheet(isPresented: Binding(get: { !issues.isEmpty }, set: { if !$0 { issues = [] } })) { ImportIssues(issues: issues) }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { load($0) }
        .fileExporter(isPresented: Binding(get: { exporting != nil }, set: { if !$0 { exporting = nil } }), document: exporting.map(AircraftDocument.init), contentType: .json,
                      defaultFilename: exporting?.identity.registration) { _ in exporting = nil }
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
                Section { ForEach(issues, id: \.self) { Notice(text: $0.message, symbol: "exclamationmark.triangle.fill", color: Ink.caution) } } header: { Text("import_failed") } footer: { Text("import_help") }
            }
            .navigationTitle("ac_import").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("common_done") { dismiss() } }
        }.presentationDetents([.medium, .large])
    }
}

struct AircraftEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var aircraft: Aircraft
    @State private var isConfirmingDiscard = false
    @State private var original: Aircraft?

    private var unit: String { aircraft.fuel.unit.rawValue }
    private var isComplete: Bool {
        let p = aircraft.performance
        return !aircraft.identity.registration.trimmingCharacters(in: .whitespaces).isEmpty && p.cruiseTas > 0 && p.climb.iasKt > 0 && p.climb.rateFpm > 0
            && p.descent.rateFpm > 0 && p.cruise.flow > 0 && aircraft.fuel.usable > 0
    }

    var body: some View {
        NavigationStack {
            Form {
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
                    NumberField(title: "ac_tas", unit: "kt", value: $aircraft.performance.cruiseTas)
                    NumberField(title: "ac_cruise_flow", unit: unit + "/h", value: $aircraft.performance.cruise.flow, digits: 1)
                    NumberField(title: "ac_ceiling", unit: "ft", value: $aircraft.performance.ceilingFt)
                    NumberField(title: "ac_climb_ias", unit: "kt", value: $aircraft.performance.climb.iasKt)
                    NumberField(title: "ac_climb_rate", unit: "fpm", value: $aircraft.performance.climb.rateFpm)
                    NumberField(title: "ac_climb_flow", unit: unit + "/h", value: $aircraft.performance.climb.flow, digits: 1)
                    NumberField(title: "ac_descent_rate", unit: "fpm", value: $aircraft.performance.descent.rateFpm)
                    NumberField(title: "ac_descent_flow", unit: unit + "/h", value: $aircraft.performance.descent.flow, digits: 1)
                } header: { Text("ac_performance") } footer: { if !isComplete { Text("ac_required") } }
                Section("ac_fuel") {
                    TextRow(title: "ac_fuel_grade", text: $aircraft.fuel.grade)
                    Picker("ac_fuel_unit", selection: $aircraft.fuel.unit) { ForEach(FuelUnit.allCases, id: \.self) { Text(verbatim: $0.rawValue) } }.pickerStyle(.menu)
                    NumberField(title: "ac_fuel_usable", unit: unit, value: $aircraft.fuel.usable, digits: 1)
                    NumberField(title: "ac_fuel_taxi", unit: unit, value: $aircraft.fuel.taxi, digits: 1)
                    NumberField(title: "ac_fuel_reserve", unit: "min", value: $aircraft.fuel.reserveMinutes)
                }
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
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(aircraft.identity.registration.isEmpty ? L("ac_new") : aircraft.identity.registration).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("common_cancel") { if original == aircraft { dismiss() } else { isConfirmingDiscard = true } } }
                ToolbarItem(placement: .confirmationAction) { Button("common_save") { model.save(aircraft); dismiss() }.disabled(!isComplete) }
            }
            .confirmationDialog("ac_discard_question", isPresented: $isConfirmingDiscard, titleVisibility: .visible) { Button("ac_discard", role: .destructive) { dismiss() } }
            .interactiveDismissDisabled(original != nil && original != aircraft)
            .onAppear { if original == nil { original = aircraft } }
        }
    }
}
