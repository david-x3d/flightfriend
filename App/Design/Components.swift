import SwiftUI

struct SampleTag: View {
    var body: some View {
        Text("common_sample")
            .font(.system(size: 12, weight: .heavy))
            .lineLimit(1).fixedSize()
            .foregroundStyle(Ink.bg)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(Ink.text, in: RoundedRectangle(cornerRadius: 5))
    }
}

/// The flight drawn to scale as one line. It stays on top of every screen.
struct FlightLine: View {
    var showsWaypoints = true

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width - 24, y: CGFloat = 12
            let at = { (nm: Double) in 12 + w * nm / SampleFlight.totalNM }
            let phase = Launch.phase
            let here = at(phase == .planned ? 0 : phase == .landed ? SampleFlight.totalNM : SampleFlight.flownNM)
            let active = phase == .planned ? 1 : 2
            let legStart = at(SampleFlight.points[active - 1].alongNM), legEnd = at(SampleFlight.points[active].alongNM)
            ZStack(alignment: .topLeading) {
                Capsule().fill(Ink.line).frame(width: w, height: 5).offset(x: 12, y: y - 2.5)
                if phase != .landed {
                    Capsule().fill(Ink.route).frame(width: legEnd - legStart, height: 5)
                        .offset(x: legStart, y: y - 2.5)
                }
                ForEach(SampleFlight.points) { p in
                    let isEnd = p.alongNM == 0 || p.alongNM == SampleFlight.totalNM
                    Circle().fill(isEnd ? Ink.text : Ink.bg)
                        .overlay(Circle().stroke(Ink.text, lineWidth: 2.5))
                        .frame(width: 11, height: 11)
                        .position(x: at(p.alongNM), y: y)
                    if showsWaypoints || isEnd {
                        Text(verbatim: p.ident)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(phase != .landed && p.ident == SampleFlight.points[active].ident ? Ink.route : Ink.muted)
                            .fixedSize()
                            .position(x: min(max(at(p.alongNM), 24), geo.size.width - 22), y: y + 19)
                    }
                }
                Image(systemName: "airplane")
                    .font(.system(size: 20, weight: .black))
                    .foregroundStyle(Ink.text)
                    .shadow(color: Ink.bg, radius: 0, x: 2).shadow(color: Ink.bg, radius: 0, x: -2)
                    .position(x: here, y: y)
            }
        }
        .frame(height: 40)
    }
}

struct FlightLineHeader: View {
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        HStack(spacing: 14) {
            if sizeClass == .regular { SampleTag() }
            VStack(spacing: 4) {
                if sizeClass != .regular {
                    HStack {
                        SampleTag()
                        Spacer()
                        eta
                    }
                }
                if Launch.phase == .unplanned {
                    Text("plan_none").font(.system(size: 16, weight: .semibold)).foregroundStyle(Ink.muted)
                        .frame(maxWidth: .infinity, alignment: .leading).frame(height: 40)
                } else {
                    FlightLine()
                }
            }
            if sizeClass == .regular { eta }
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 4)
        .background(Ink.panel.ignoresSafeArea(edges: .top))
    }

    @ViewBuilder private var eta: some View {
        if Launch.phase != .unplanned { etaLabel }
    }

    private var etaLabel: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(Launch.phase == .landed ? "log_landed" : "ab_eta").font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.muted)
            Text(verbatim: Fmt.utc(SampleFlight.eta)).font(.readout(20))
        }
        .fixedSize()
    }
}

/// Large number with its label above and unit beside it.
struct Readout: View {
    let label: LocalizedStringKey
    let value: String
    var unit: LocalizedStringKey? = nil
    var size: CGFloat = 30
    var color: Color = Ink.text

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.muted)
                .lineLimit(1).minimumScaleFactor(0.75)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(verbatim: value).font(.readout(size)).foregroundStyle(color)
                if let unit {
                    Text(unit).font(.system(size: 14, weight: .medium)).foregroundStyle(Ink.muted)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.6)
        }
        .accessibilityElement(children: .combine)
    }
}

struct Panel<Content: View>: View {
    var title: LocalizedStringKey? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title { Text(title).font(.system(size: 17, weight: .bold)) }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.panel, in: RoundedRectangle(cornerRadius: 14))
    }
}

struct Row: View {
    let label: LocalizedStringKey
    let value: String
    var unit: LocalizedStringKey? = nil
    var color: Color = Ink.text

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(label).font(.system(size: 15)).foregroundStyle(Ink.muted)
            Spacer(minLength: 12)
            Text(verbatim: value).font(.readout(17)).foregroundStyle(color).multilineTextAlignment(.trailing)
            if let unit { Text(unit).font(.system(size: 13)).foregroundStyle(Ink.muted) }
        }
    }
}

struct TouchButton: View {
    enum Kind { case primary, secondary }
    let title: LocalizedStringKey
    let symbol: String
    var kind: Kind = .secondary
    var fills = true
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                Text(title).lineLimit(1).minimumScaleFactor(0.75)
            }
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(kind == .primary ? Ink.bg : Ink.touch)
            .padding(.horizontal, 14)
            .frame(maxWidth: fills ? .infinity : nil).frame(height: 52)
            .background(kind == .primary ? Ink.touch : Ink.raised, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}

struct Banner: View {
    let symbol: String
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let color: Color

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 24, weight: .bold))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 18, weight: .bold))
                Text(detail).font(.system(size: 15, weight: .medium))
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Ink.bg)
        .padding(14)
        .background(color, in: RoundedRectangle(cornerRadius: 14))
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Labelled form field. The mockup shows values; editing arrives with the real data model.
struct Field: View {
    let label: LocalizedStringKey
    let value: String
    var unit: LocalizedStringKey? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.muted)
                .lineLimit(1).minimumScaleFactor(0.8)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(verbatim: value).font(.readout(18)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                if let unit { Text(unit).font(.system(size: 14)).foregroundStyle(Ink.muted) }
            }
            .padding(.horizontal, 12).frame(height: 46)
            .background(Ink.raised, in: RoundedRectangle(cornerRadius: 9))
        }
        .frame(maxWidth: .infinity)
    }
}

struct Check: View {
    let label: LocalizedStringKey
    let on: Bool

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: on ? "checkmark.square.fill" : "square").font(.system(size: 22))
                .foregroundStyle(on ? Ink.touch : Ink.muted)
            Text(label).font(.system(size: 16)).lineLimit(1).minimumScaleFactor(0.75)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

/// Side by side on iPad, stacked on iPhone.
struct Split<A: View, B: View>: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    var secondWidth: CGFloat? = nil
    @ViewBuilder var first: A
    @ViewBuilder var second: B

    var body: some View {
        ScrollView {
            if sizeClass == .regular {
                HStack(alignment: .top, spacing: 14) {
                    VStack(spacing: 14) { first }.frame(maxWidth: .infinity)
                    VStack(spacing: 14) { second }.frame(minWidth: 0, maxWidth: secondWidth ?? .infinity)
                }
                .padding(16)
            } else {
                VStack(spacing: 14) { first; second }.padding(12)
            }
        }
    }
}
