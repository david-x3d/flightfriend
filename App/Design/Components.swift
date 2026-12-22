import FlightCore
import SwiftUI

/// Small status pill, for example flight category or SIM.
struct Chip: View {
    let text: String
    let color: Color
    var body: some View {
        Text(verbatim: text).font(.caption.weight(.heavy)).foregroundStyle(Ink.bg).lineLimit(1).fixedSize()
            .padding(.horizontal, 8).padding(.vertical, 3).background(color, in: .rect(cornerRadius: 5))
    }
}

/// Looks like the tab bar at the top. The system's segmented control is a lighter gray.
struct PageBar<Page: Hashable>: View {
    let pages: [Page]
    let title: (Page) -> String
    @Binding var page: Page
    var body: some View {
        HStack(spacing: 4) {
            ForEach(pages, id: \.self) { p in
                Button { withAnimation(.snappy) { page = p } } label: {
                    Text(verbatim: title(p)).font(.body.weight(p == page ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(Ink.text).frame(maxWidth: .infinity, minHeight: 44)
                        .background(.white.opacity(p == page ? 0.16 : 0), in: .capsule).contentShape(.capsule)
                }
                .buttonStyle(.plain).accessibilityAddTraits(p == page ? .isSelected : [])
            }
        }
        .padding(4).glass(.capsule)
    }
}

/// Name on the left, tabular value on the right.
struct ValueRow: View {
    let title: Text
    let value: String
    let tint: Color
    init(title: LocalizedStringKey, value: String, tint: Color = Ink.text) { self.title = Text(title); self.value = value; self.tint = tint }
    /// For names that are looked up at run time.
    init(name: String, value: String) { title = Text(verbatim: name); self.value = value; tint = Ink.text }
    var body: some View {
        LabeledContent { Text(verbatim: value).monospacedDigit().fontWeight(.semibold).foregroundStyle(tint) } label: { title }
    }
}

struct Notice: View {
    let text: String
    let symbol: String
    let color: Color
    var body: some View {
        Label { Text(verbatim: text).foregroundStyle(Ink.text).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: symbol).foregroundStyle(color) }
    }
}

/// Full-width banner for conditions that need action.
struct AlertBanner: View {
    let text: Text
    let symbol: String
    let color: Color
    init(text: LocalizedStringKey, symbol: String, color: Color) { self.text = Text(text); self.symbol = symbol; self.color = color }
    /// For text that is put together at run time.
    init(message: String, symbol: String, color: Color) { text = Text(verbatim: message); self.symbol = symbol; self.color = color }
    var body: some View {
        Label { text } icon: { Image(systemName: symbol) }.font(.headline).foregroundStyle(Ink.bg)
            .padding(.horizontal, 16).frame(minHeight: 44).background(color, in: .capsule)
            .accessibilityAddTraits(.updatesFrequently)
    }
}

/// Number entry that accepts the local decimal separator.
struct NumberField: View {
    let title: LocalizedStringKey
    let unit: String
    @Binding var value: Double
    var digits = 0
    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                TextField(title, value: $value, format: .number.precision(.fractionLength(0...digits)))
                    .keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit().frame(minWidth: 70)
                    .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) {
                        ($0.object as? UITextField)?.selectAll(nil)
                    }
                Text(verbatim: unit).foregroundStyle(.secondary).frame(minWidth: 34, alignment: .leading)
            }
        }
    }
}

struct TextRow: View {
    let title: LocalizedStringKey
    @Binding var text: String
    var capitals = false
    var body: some View {
        LabeledContent(title) {
            TextField(title, text: $text).multilineTextAlignment(.trailing).autocorrectionDisabled()
                .textInputAutocapitalization(capitals ? .characters : .sentences)
        }
    }
}

struct WaypointRow: View {
    let waypoint: Waypoint
    var detail: String?
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).foregroundStyle(Ink.muted).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: waypoint.ident + (waypoint.runway.map { " / " + $0 } ?? "")).font(.headline).lineLimit(1)
                Text(verbatim: waypoint.name.isEmpty ? Fmt.coordinate(waypoint.coordinate) : waypoint.name)
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if let detail { Text(verbatim: detail).font(.subheadline).monospacedDigit().foregroundStyle(.secondary).lineLimit(1).fixedSize() }
        }
        .contentShape(.rect)
    }
    private var symbol: String {
        switch waypoint.kind {
        case .airport: "airplane.circle"
        case .navaid, .radial: "hexagon"
        case .fix, .reportingPoint: "triangle"
        case .coordinate, .map: "mappin"
        }
    }
}

/// Keeps lists at a comfortable reading width on a landscape iPad.
private struct ReadableWidth: ViewModifier {
    @State private var width: CGFloat = 0
    func body(content: Content) -> some View {
        // Not contentMargins: sheets inherit those and shrink their lists to a sliver.
        content.safeAreaPadding(.horizontal, width > 840 ? (width - 800) / 2 : 0)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .glassPage()
    }
}

extension View {
    func readableWidth() -> some View { modifier(ReadableWidth()) }
}
