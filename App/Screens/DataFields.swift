import FlightCore
import SwiftUI

/// Row of readouts. Tap one to choose what it shows.
struct DataFieldBar: View {
    @Environment(AppModel.self) private var model
    let count: Int
    /// For a bar that has only half of the screen.
    var twoRows = false
    @State private var editing: Slot?
    struct Slot: Identifiable { let id: Int }

    var body: some View {
        let snapshot = model.snapshot
        let rows = count > 4 && count % 4 == 0 && (twoRows || UIDevice.current.userInterfaceIdiom == .phone) ? 2 : 1
        Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            ForEach(0..<rows, id: \.self) { row in
                GridRow {
                    ForEach(0..<(count / rows), id: \.self) { column in
                        let i = row * (count / rows) + column
                        Button { editing = Slot(id: i) } label: { cell(model.fields[i], snapshot, isLast: column == count / rows - 1) }.buttonStyle(.plain)
                    }
                }
            }
        }
        .glass(.rect(cornerRadius: 22), tint: Ink.bg.opacity(0.55), interactive: true)
        .sheet(item: $editing) { slot in FieldPicker(slot: slot.id).glassSheet() }
        .task { if Demo.sheet == "field" { try? await Task.sleep(for: .seconds(4)); editing = Slot(id: 0) } }
    }

    private func cell(_ kind: DataFieldKind, _ s: FlightSnapshot, isLast: Bool) -> some View {
        let parts = s.value(kind)?.parts
        return VStack(spacing: 1) {
            Text(verbatim: kind.label).font(.caption.weight(.semibold)).foregroundStyle(Ink.muted)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(verbatim: parts?.value ?? "– –").font(.title2.weight(.semibold)).monospacedDigit().foregroundStyle(color(kind))
                if let unit = parts?.unit, !unit.isEmpty { Text(verbatim: unit).font(.caption).foregroundStyle(Ink.muted) }
            }
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(.horizontal, 4).padding(.vertical, 7)
        .frame(maxWidth: .infinity, minHeight: 54)
        .overlay(alignment: .trailing) { Rectangle().fill(.white.opacity(isLast ? 0 : 0.12)).frame(width: 1).padding(.vertical, 10) }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: kind.explanation))
        .accessibilityValue(Text(verbatim: parts.map { $0.value + " " + $0.unit } ?? L("common_no_value")))
        .accessibilityHint(Text("map_field_hint"))
        .accessibilityIdentifier("field-\(kind.rawValue)")
    }

    private func color(_ kind: DataFieldKind) -> Color {
        switch kind {
        case .nextIdent, .nextDistance, .nextBearing, .nextEte, .nextEta, .desiredTrack, .crossTrack: Ink.route
        case .fuelRemaining, .fuelAtDestination, .endurance: model.isFuelLow ? Ink.warning : Ink.ok
        default: Ink.text
        }
    }
}

struct FieldPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let slot: Int

    var body: some View {
        let snapshot = model.snapshot
        NavigationStack {
            List {
                ForEach(DataFieldKind.Group.allCases) { group in
                    Section(L("fieldgroup_\(group.rawValue)")) {
                        ForEach(group.fields) { kind in
                            Button {
                                model.fields[slot] = kind
                                dismiss()
                            } label: {
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(verbatim: kind.label).font(.headline).foregroundStyle(Ink.text)
                                        Text(verbatim: kind.explanation).font(.subheadline).foregroundStyle(Ink.muted)
                                    }
                                    Spacer()
                                    if let p = snapshot.value(kind)?.parts {
                                        Text(verbatim: p.value + " " + p.unit).monospacedDigit().foregroundStyle(Ink.muted)
                                    }
                                    if model.fields[slot] == kind { Image(systemName: "checkmark").fontWeight(.semibold) }
                                }
                                .frame(minHeight: 44)
                            }
                            .accessibilityAddTraits(model.fields[slot] == kind ? .isSelected : [])
                        }
                    }.glassRows()
                }
            }
            .glassPage()
            .navigationTitle("map_choose_field").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("common_cancel") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button("map_reset_fields", systemImage: "arrow.counterclockwise") { model.fields = AppModel.defaultFields; dismiss() } }
            }
        }
    }
}
