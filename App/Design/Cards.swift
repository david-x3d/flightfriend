import FlightCore
import SwiftUI

/// Scrolling page made of cards.
struct CardPage<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView {
            VStack(spacing: 16) { content }
                .padding(16).frame(maxWidth: 1040).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .glassPage()
    }
}

struct Card<Content: View>: View {
    var title: LocalizedStringKey?
    var symbol = ""
    var highlight: Color?
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let title { Label(title, systemImage: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(Ink.muted).accessibilityAddTraits(.isHeader) }
            content
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect(cornerRadius: 24))
        .glass(.rect(cornerRadius: 24))
        .overlay { if let highlight { RoundedRectangle(cornerRadius: 24).strokeBorder(highlight, lineWidth: 1.5) } }
    }
}

/// One column on a phone, two or three on an iPad.
struct CardGrid<Content: View>: View {
    var minimum: CGFloat = 330
    @ViewBuilder let content: Content
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minimum), spacing: 16, alignment: .top)], alignment: .leading, spacing: 16) { content }
    }
}

struct Stat: View {
    let label: String
    let value: String
    var tint = Ink.text
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: label).font(.caption.weight(.semibold)).foregroundStyle(Ink.muted)
            Text(verbatim: value).font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(tint).contentTransition(.numericText())
        }
        .lineLimit(1).minimumScaleFactor(0.65)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}

/// Card that opens something when pressed.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.975 : 1).opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}

/// Compass ring, true north up.
private struct CompassRing: View {
    var body: some View {
        Canvas { c, s in
            let r = min(s.width, s.height) / 2, o = CGPoint(x: s.width / 2, y: s.height / 2)
            c.stroke(Path(ellipseIn: CGRect(x: o.x - r + 1, y: o.y - r + 1, width: 2 * r - 2, height: 2 * r - 2)), with: .color(.white.opacity(0.22)), lineWidth: 1.5)
            for a in stride(from: 0, to: 360, by: 30) {
                let t = Double(a) * .pi / 180, n = a % 90 == 0 ? r * 0.16 : r * 0.09
                var p = Path()
                p.move(to: CGPoint(x: o.x + sin(t) * (r - 3), y: o.y - cos(t) * (r - 3)))
                p.addLine(to: CGPoint(x: o.x + sin(t) * (r - 3 - n), y: o.y - cos(t) * (r - 3 - n)))
                c.stroke(p, with: .color(a == 0 ? Ink.touch : .white.opacity(0.5)), lineWidth: a == 0 ? 3 : 1.5)
            }
        }
    }
}

/// Magnetic heading to steer on one leg.
struct HeadingDial: View {
    let heading: Double
    let color: Color
    var body: some View {
        ZStack {
            CompassRing()
            Image(systemName: "location.north.fill").font(.system(size: 17)).foregroundStyle(color).offset(y: -31).rotationEffect(.degrees(heading))
            VStack(spacing: -1) {
                Text(verbatim: Fmt.course(heading)).font(.headline).monospacedDigit()
                Text(verbatim: "MH").font(.caption2.weight(.semibold)).foregroundStyle(Ink.muted)
            }
        }
        .frame(width: 96, height: 96).accessibilityElement(children: .combine)
    }
}

/// Departure, waypoints at their true spacing, destination.
struct RouteStrip: View {
    let result: PlanResult

    /// Position of every waypoint as a share of the total distance.
    private var stops: [CGFloat] {
        var flown = 0.0, list: [CGFloat] = [0]
        for leg in result.legs {
            flown += leg.distance
            list.append(CGFloat(flown / max(result.distance, 0.1)))
        }
        return list
    }

    var body: some View {
        let first = result.legs.first?.from.ident ?? "", last = result.legs.last?.to.ident ?? ""
        HStack(spacing: 14) {
            Text(verbatim: first).font(.title.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6)
            Canvas { c, s in
                let y: CGFloat = s.height / 2, width: CGFloat = s.width - 10
                var line = Path()
                line.move(to: CGPoint(x: 5, y: y))
                line.addLine(to: CGPoint(x: 5 + width, y: y))
                c.stroke(line, with: .color(Ink.route), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                for share in stops {
                    let dot = Path(ellipseIn: CGRect(x: share * width, y: y - 5, width: 10, height: 10))
                    c.fill(dot, with: .color(Ink.bg))
                    c.stroke(dot, with: .color(.white), lineWidth: 2.5)
                }
            }.frame(height: 24).accessibilityHidden(true)
            Text(verbatim: last).font(.title.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6)
        }
    }
}

/// Fuel on board split into trip, reserve and spare. The outline is the tank.
struct TankBar: View {
    let result: PlanResult
    let block: Double
    let capacity: Double
    var body: some View {
        let full = max(capacity, block, result.required, 0.1)
        let trip = min(block, result.used), reserve = min(max(0, block - result.used), result.reserve), spare = max(0, block - result.required)
        GeometryReader { g in
            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    Rectangle().fill(Ink.data).frame(width: g.size.width * trip / full)
                    Rectangle().fill(result.isFuelSufficient ? Ink.caution : Ink.warning).frame(width: g.size.width * reserve / full)
                    Rectangle().fill(Ink.ok).frame(width: g.size.width * spare / full)
                }
                // Fuel that is needed for trip and reserve.
                Rectangle().fill(.white).frame(width: 3).offset(x: min(g.size.width - 3, g.size.width * result.required / full))
            }
        }
        .frame(height: 34).background(.white.opacity(0.1)).clipShape(.rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.25)) }
        .animation(.snappy, value: block).accessibilityHidden(true)
    }
}

struct ColorKey: View {
    let title: LocalizedStringKey
    let value: String
    let color: Color
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Circle().fill(color).frame(width: 10, height: 10).padding(.top, 5)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption).foregroundStyle(Ink.muted)
                Text(verbatim: value).font(.headline).monospacedDigit()
            }
        }
        .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}
