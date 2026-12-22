import FlightCore
import SwiftUI

extension AircraftLanguage {
    /// The one that fits the texts of the app.
    static var app: AircraftLanguage { Bundle.main.preferredLocalizations.first?.hasPrefix("de") == true ? .german : .english }
}

/// Explains the aircraft file. The copied text holds everything needed to write one elsewhere.
struct AircraftFormatHelp: View {
    @Environment(\.dismiss) private var dismiss
    @State private var isCopied = false
    @State private var language = AircraftLanguage.app

    var body: some View {
        NavigationStack {
            CardPage {
                Card {
                    Text("json_intro")
                    Picker("json_language", selection: $language) {
                        ForEach(AircraftLanguage.allCases, id: \.self) { Text(verbatim: L("json_language_\($0.rawValue)")).tag($0) }
                    }.pickerStyle(.segmented).onChange(of: language) { isCopied = false }
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Self.rules(language), id: \.self) { rule in
                            Label { Text(verbatim: rule) } icon: { Image(systemName: "checkmark").foregroundStyle(Ink.ok) }
                        }
                    }
                    HStack(spacing: 12) {
                        Button {
                            UIPasteboard.general.string = Self.document(language)
                            isCopied = true
                        } label: {
                            Label(isCopied ? "json_copied" : "json_copy", systemImage: isCopied ? "checkmark" : "doc.on.doc").lineLimit(1).frame(maxWidth: .infinity, minHeight: 32)
                        }.glassButton(prominent: true)
                        ShareLink(item: Self.document(language)) { Label("json_share", systemImage: "square.and.arrow.up").lineLimit(1).frame(maxWidth: .infinity, minHeight: 32) }.glassButton()
                    }
                    .controlSize(.large).font(.headline).sensoryFeedback(.success, trigger: isCopied)
                }
                Card(title: "json_example", symbol: "curlybraces") {
                    Text(verbatim: AircraftFormat.example(language)).font(.footnote.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(AircraftFormat.blocks, id: \.self) { block in
                    Card {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: L(block.label)).font(.headline)
                            Text(verbatim: language.path(block.path)).font(.subheadline.monospaced()).foregroundStyle(Ink.muted)
                        }.accessibilityAddTraits(.isHeader)
                        ForEach(block.fields, id: \.self) { f in
                            Divider()
                            row(f)
                        }
                    }
                }
            }
            .navigationTitle("json_title").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("common_done") { dismiss() } } }
        }
        .task(id: isCopied) {
            guard isCopied else { return }
            try? await Task.sleep(for: .seconds(2))
            isCopied = false
        }
    }

    private func row(_ f: AircraftFormat.Field) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: language.path(f.key)).font(.body.monospaced().weight(.semibold))
                Text(verbatim: L(f.label)).font(.subheadline).foregroundStyle(Ink.muted)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(verbatim: Self.values(f)).multilineTextAlignment(.trailing).monospacedDigit()
                Text(verbatim: Self.need(f)).font(.subheadline).foregroundStyle(f.need == .optional ? Ink.muted : Ink.ok).multilineTextAlignment(.trailing)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private static func values(_ f: AircraftFormat.Field) -> String {
        if !f.options.isEmpty { return f.options.joined(separator: ", ") }
        let type = L("expected_\(f.type.rawValue)")
        guard let limits = f.limits else { return type }
        return f.unit.isEmpty ? "\(type), \(limits)" : "\(type), \(limits) (\(f.unit))"
    }

    private static func need(_ f: AircraftFormat.Field) -> String {
        switch f.need {
        case .always: L("json_required")
        case .withBlock: L("json_required_block")
        case .optional: L("json_optional")
        }
    }

    private static func rules(_ l: AircraftLanguage) -> [String] {
        let balance = l.path("masse_schwerpunkt")
        return [L("json_rule_names"), L("json_rule_numbers"), L("json_rule_units", l.path("fuel.einheit"), balance), L("json_rule_optional", balance), L("json_rule_corners", l.path("grenzen")), L("json_rule_values")]
    }

    /// Plain text with rules, every field and the example.
    static func document(_ l: AircraftLanguage) -> String {
        var out = [L("json_document"), ""] + rules(l).map { "- " + $0 }
        out += ["", "schema_version: \(Aircraft.schemaVersion), \(L("json_required"))"]
        for b in AircraftFormat.blocks {
            out += ["", "\(l.path(b.path)): \(L(b.label))"]
            out += b.fields.map { "- \(l.path($0.key)): \(L($0.label)). \(values($0)). \(need($0))" }
        }
        return (out + ["", L("json_example") + ":", "", AircraftFormat.example(l)]).joined(separator: "\n")
    }
}
