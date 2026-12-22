import FlightCore
import SwiftUI

/// Compares the new route with the present one. Nothing changes until the pilot confirms.
struct NewRouteCard: View {
    @Environment(AppModel.self) private var model
    let route: NewRoute

    var body: some View {
        let new = model.values(for: route), old = model.values(for: nil)
        let from2013 = route.waypoints[route.target...].filter { $0.name == OldFixes.label }.map(\.ident)
        Card {
            VStack(alignment: .leading, spacing: 2) {
                Text("route_new").font(.subheadline.weight(.semibold)).foregroundStyle(Ink.muted)
                Text(verbatim: route.waypoints[route.target...].map(\.ident).joined(separator: " ")).font(.headline).foregroundStyle(Ink.route).lineLimit(2)
            }
            HStack(alignment: .top, spacing: 10) {
                value("DIST", new, old, .destinationDistance)
                value("ETE", new, old, .destinationEte)
                value("ETA", new, old, .destinationEta)
                value(L("fuel_landing"), new, old, .fuelAtDestination, tint: isLow(new) ? Ink.warning : Ink.ok)
            }
            HStack {
                Text("route_next")
                Spacer(minLength: 8)
                Picker("route_next", selection: Binding(get: { route.target }, set: { model.newRoute?.target = $0 })) {
                    ForEach(Array(route.waypoints.enumerated()), id: \.offset) { i, w in Text(verbatim: w.ident).tag(i) }
                }.labelsHidden().tint(Ink.touch)
            }.font(.headline).frame(minHeight: 44)
            if model.lastFix == nil { Notice(text: L("route_no_position"), symbol: "location.slash.fill", color: Ink.warning) }
            else if let f = model.lastFix, model.fix == nil || model.positionState == .stale { Notice(text: L("route_old_position", Fmt.utc(f.time)), symbol: "location.slash.fill", color: Ink.caution) }
            if !model.unknownPoints.isEmpty { Notice(text: L("route_skipped", model.unknownPoints.joined(separator: ", ")), symbol: "exclamationmark.triangle.fill", color: Ink.caution) }
            if !from2013.isEmpty { Notice(text: L("fixes_in_route", from2013.joined(separator: ", ")), symbol: "calendar", color: Ink.caution) }
            if isLow(new) { Notice(text: L("route_low_fuel"), symbol: "fuelpump.fill", color: Ink.warning) }
            HStack(spacing: 12) {
                Button { model.newRoute = nil } label: { Text("common_cancel").frame(maxWidth: .infinity, minHeight: 36) }.glassButton()
                Button { model.useNewRoute() } label: { Text("route_use").fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 36) }.glassButton(prominent: true).accessibilityIdentifier("route-use")
            }.controlSize(.large)
        }
        .frame(maxWidth: 620)
    }

    private func value(_ label: String, _ new: FlightSnapshot, _ old: FlightSnapshot, _ kind: DataFieldKind, tint: Color = Ink.text) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Stat(label: label, value: text(new.value(kind)), tint: new.value(kind) == nil ? Ink.muted : tint)
            Text(verbatim: L("route_before", text(old.value(kind)))).font(.caption).monospacedDigit().foregroundStyle(Ink.muted).lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private func text(_ v: DataFieldValue?) -> String {
        switch v {
        case .nauticalMiles(let d): Fmt.dist(d)
        case .duration(let m): Fmt.duration(minutes: m) + " h"
        case .utc(let d): Fmt.utc(d)
        case .fuel(let f, let unit): Fmt.fuel(f, unit)
        default: "–"
        }
    }

    private func isLow(_ s: FlightSnapshot) -> Bool {
        guard let a = model.currentAircraft, case .fuel(let left, _)? = s.value(.fuelAtDestination) else { return false }
        return left < a.fuel.reserveMinutes / 60 * a.performance.cruise.flow
    }
}

struct UndoRouteBar: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        HStack(spacing: 16) {
            Label("route_changed", systemImage: "checkmark.circle.fill").foregroundStyle(Ink.text)
            Button("route_undo", systemImage: "arrow.uturn.backward") { model.undoRouteChange() }.foregroundStyle(Ink.touch).frame(minHeight: 48).contentShape(.rect).accessibilityIdentifier("route-undo")
        }
        .font(.headline).lineLimit(1).fixedSize().padding(.horizontal, 20).frame(minHeight: 56).glass(.capsule, tint: Ink.bg.opacity(0.55))
        .sensoryFeedback(.success, trigger: model.beforeChange?.log.routeChanges?.count, condition: { _, _ in true })
    }
}

/// When and how the route was changed during a recorded flight.
struct RouteChangeList: View {
    @Environment(\.dismiss) private var dismiss
    let changes: [RouteChange]
    var body: some View {
        NavigationStack {
            List(Array(changes.enumerated()), id: \.offset) { _, c in
                Section {
                    row("route_from", c.from, Ink.muted)
                    row("route_to", c.to, Ink.route)
                    ValueRow(title: "route_next", value: c.next)
                } header: { Text(verbatim: Fmt.utc(c.time)) }.glassRows()
            }
            .glassPage()
            .navigationTitle("route_changes").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("common_done") { dismiss() } }
        }
    }

    private func row(_ title: LocalizedStringKey, _ route: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline).foregroundStyle(Ink.muted)
            Text(verbatim: route).font(.body.monospaced()).foregroundStyle(color)
        }.accessibilityElement(children: .combine)
    }
}
