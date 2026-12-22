import FlightCore
import SwiftUI

extension ImportFailure {
    var message: String {
        switch self {
        case .empty: L("import_empty")
        case .unreadable: L("import_no_text")
        case .notAFlightPlan: L("import_bad_fpl")
        case .noWaypoints(let names): names.isEmpty ? L("import_no_points") : L("import_unknown_points", names.prefix(12).joined(separator: ", "))
        case .aircraft: L("import_failed")
        }
    }
}

extension Toast {
    init(route: ParsedRoute) {
        let missing = route.notes.filter { $0.kind == .unknown || $0.kind == .invalidRadial }
        if route.waypoints.isEmpty { self.init(text: L("plan_not_applied"), symbol: "xmark.circle.fill", color: Ink.warning) }
        else if missing.isEmpty { self.init(text: L("plan_applied")) }
        else { self.init(text: L("plan_partly_applied", missing.map(\.token).joined(separator: ", ")), symbol: "exclamationmark.triangle.fill", color: Ink.caution) }
    }
}

/// Takes a flight plan or an aircraft from pasted text, from the app's folder or from the file picker.
/// For a change of route in flight it also offers the saved plans and leaves out aircraft.
struct ImportSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    var isRouteChange = false
    let onDone: (Toast) -> Void
    @State private var text = ""
    @State private var files: [AppFiles.Item] = []
    @State private var problems: [String] = []
    @State private var problemTitle = ""
    @State private var editing: Aircraft?

    var body: some View {
        NavigationStack {
            Form { Group {
                if !problems.isEmpty {
                    Section {
                        ForEach(problems, id: \.self) { Notice(text: $0, symbol: "exclamationmark.triangle.fill", color: Ink.caution) }
                    } header: { Text(verbatim: problemTitle) }
                }
                Section {
                    TextEditor(text: $text).font(.body.monospaced()).scrollContentBackground(.hidden).frame(minHeight: 130, maxHeight: 220)
                        .autocorrectionDisabled().textInputAutocapitalization(.never).accessibilityLabel(Text("import_paste")).accessibilityIdentifier("import-text")
                        .overlay(alignment: .topLeading) {
                            if text.isEmpty { Text(isRouteChange ? "route_change_prompt" : "import_prompt").foregroundStyle(Ink.muted).padding(.top, 8).padding(.leading, 5).allowsHitTesting(false) }
                        }
                    HStack(spacing: 12) {
                        PasteButton(payloadType: String.self) { pasted in
                            let all = pasted.joined(separator: "\n")
                            Task { @MainActor in text = all }
                        }.tint(Ink.route)
                        Spacer()
                        Button(model.isRecording ? "route_change_preview" : "import_use", systemImage: model.isRecording ? "map" : "arrow.down.doc") { read(Data(text.utf8), title: L("import_paste")) }
                            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).glassButton()
                    }
                } header: { Text("import_paste") }
                if isRouteChange {
                    Section("plan_saved") {
                        ForEach(model.savedPlans) { p in
                            Button { use(p) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: p.title).font(.headline).foregroundStyle(Ink.text)
                                    Text(verbatim: p.waypoints.map(\.ident).joined(separator: " ")).font(.subheadline).foregroundStyle(Ink.muted).lineLimit(2)
                                }.frame(minHeight: 48)
                            }
                        }
                        if model.savedPlans.isEmpty { Text("plan_none_saved").foregroundStyle(.secondary) }
                    }
                }
                Section {
                    Button("import_pick", systemImage: "folder") { pick() }.frame(minHeight: 44)
                    ForEach(files.filter { !isRouteChange || $0.isFlightPlan }) { file in
                        Button { read(file.url) } label: {
                            HStack(spacing: 14) {
                                Image(systemName: file.isFlightPlan ? "point.topleft.down.to.point.bottomright.curvepath" : "airplane").foregroundStyle(Ink.muted).frame(width: 26)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: file.name).font(.headline).foregroundStyle(Ink.text).lineLimit(2)
                                    Text(verbatim: file.date.formatted(date: .abbreviated, time: .shortened)).font(.subheadline).foregroundStyle(Ink.muted)
                                }
                            }.frame(minHeight: 48)
                        }
                        .swipeActions { Button("common_delete", systemImage: "trash", role: .destructive) { delete(file) } }
                    }
                } header: { Text("import_files") } footer: { Text("import_files_help") }
            }.glassRows() }
            .glassPage()
            .navigationTitle(isRouteChange ? "route_change" : "import_title").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("common_cancel") { dismiss() } }
            .onAppear { files = AppFiles.importable() }
            // Files may have been added from the Files app or a computer in the meantime.
            .onChange(of: scenePhase) { if scenePhase == .active { files = AppFiles.importable() } }
            .sheet(item: $editing, onDismiss: { dismiss() }) { AircraftEditor(aircraft: $0).glassSheet() }
            .sensoryFeedback(.warning, trigger: problems) { _, new in !new.isEmpty }
        }
    }

    private func use(_ p: FlightPlan) {
        model.preview(p.waypoints, name: p.name)
        finish()
    }

    /// In flight the map shows the preview. Without a position a single point is not a route.
    private func finish() {
        if model.newRoute == nil { show([L("route_change_too_short")], title: L("route_change")) } else { dismiss() }
    }

    private func pick() {
        FilePicker.open {
            files = AppFiles.importable()
            switch $0 {
            case .success(let urls): if let url = urls.first { read(url) }
            case .failure(let error): show([error.localizedDescription], title: L("import_failed"))
            }
        }
    }

    private func read(_ url: URL) {
        let name = url.lastPathComponent
        do {
            // Nothing this app imports is larger. A wrong pick would otherwise fill the memory.
            guard try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 < 10_000_000 else { return show([L("import_too_large")], title: name) }
            read(try Data(contentsOf: url), title: name)
        } catch { show([error.localizedDescription], title: name) }
    }

    private func read(_ data: Data, title: String) {
        do {
            switch try ImportReader.read(data, lookup: model.index, date: model.plan.departureTime, near: model.isRecording ? model.lastFix?.coordinate : nil) {
            case .aircraft where isRouteChange: show([L("route_change_aircraft")], title: title)
            case .aircraft(let a): problems = []; editing = a
            case .route(let route):
                model.apply(route)
                if model.isRecording { return finish() }
                onDone(Toast(route: route))
                dismiss()
            }
        } catch let failure as ImportFailure {
            if case .aircraft(let issues) = failure { show(issues.map(\.message), title: title) } else { show([failure.message], title: title) }
        } catch { show([error.localizedDescription], title: title) }
    }

    private func show(_ messages: [String], title: String) { problemTitle = title; problems = messages }

    private func delete(_ file: AppFiles.Item) {
        do { try FileManager.default.removeItem(at: file.url) } catch { show([error.localizedDescription], title: file.name) }
        files = AppFiles.importable()
    }
}
