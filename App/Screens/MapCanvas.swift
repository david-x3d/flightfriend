import SwiftUI

struct MapProjection {
    var scale: Double      // points per nautical mile
    var rotation: Double   // true bearing at the top of the screen
    var pan: CGSize = .zero
    var anchor: CGPoint    // where the center sits, as a fraction of the view
    var center: CGPoint    // world position in NM

    func origin(in size: CGSize) -> CGPoint {
        CGPoint(x: size.width * anchor.x + pan.width, y: size.height * anchor.y + pan.height)
    }

    func point(_ x: Double, _ y: Double, in size: CGSize) -> CGPoint {
        let dx = (x - center.x) * scale, dy = -(y - center.y) * scale
        let r = -rotation * .pi / 180, o = origin(in: size)
        return CGPoint(x: o.x + dx * cos(r) - dy * sin(r), y: o.y + dx * sin(r) + dy * cos(r))
    }
}

/// Stand-in for the MapLibre view that replaces it in phase 2.
struct MapCanvas: View {
    typealias Project = (Double, Double) -> CGPoint
    let projection: MapProjection
    let ship: SampleFlight.Aircraft
    var selected: String? = nil
    var showsAirspaces = true
    /// Index of the magenta leg, or nil when the route is only background.
    var activeLeg: Int? = 1
    var track: [SampleFlight.LogPoint] = []

    private struct Airspace {
        let name: String, upper: String, lower: String, color: Color
        let shape: [(Double, Double)], label: (Double, Double)
    }

    private static func circle(_ x: Double, _ y: Double, _ r: Double) -> [(Double, Double)] {
        stride(from: 0.0, to: 360, by: 5).map { (x + r * sin($0 * .pi / 180), y + r * cos($0 * .pi / 180)) }
    }

    private static let airspaces = [
        Airspace(name: "CTR XNOR", upper: "2500", lower: "GND", color: Ink.airspace,
                 shape: circle(0, 0, 6), label: (-10.5, 2)),
        Airspace(name: "CTR XSEE", upper: "2700", lower: "GND", color: Ink.airspace,
                 shape: circle(58, -44, 5.5), label: (67.5, -36.5)),
        Airspace(name: "TMA XSEE", upper: "FL 100", lower: "4500", color: Ink.airspace,
                 shape: [(41, -31), (62, -29), (76, -42), (70, -60), (46, -58), (36, -45)], label: (45, -40)),
        Airspace(name: "R-X1", upper: "FL 80", lower: "GND", color: Ink.warning,
                 shape: [(30, 3), (39, 5), (42, -5), (33, -8)], label: (36, -1)),
    ]

    var body: some View {
        Canvas { ctx, size in
            let at: Project = { projection.point($0, $1, in: size) }
            drawRelief(ctx, size)
            drawRiver(ctx, at)
            if showsAirspaces { Self.airspaces.forEach { draw($0, ctx, at) } }
            drawRoute(ctx, at)
            if !track.isEmpty { drawTrack(ctx, at) }
            SampleFlight.airfields.forEach { draw($0, ctx, at) }
            drawNavaid(ctx, at)
            drawShip(ctx, at)
            drawScale(ctx, size)
        }
        .background(Ink.bg)
    }

    private func drawRelief(_ base: GraphicsContext, _ size: CGSize) {
        guard let relief = SampleImages.relief else { return }
        var ctx = base
        let o = projection.origin(in: size), s = projection.scale
        ctx.translateBy(x: o.x, y: o.y)
        ctx.rotate(by: .degrees(-projection.rotation))
        let rect = CGRect(x: (SampleImages.reliefWest - projection.center.x) * s,
                          y: -(SampleImages.reliefNorth - projection.center.y) * s,
                          width: SampleImages.reliefSpan * s, height: SampleImages.reliefSpan * s)
        ctx.draw(Image(decorative: relief, scale: 1), in: rect)
    }

    private func path(_ points: [(Double, Double)], _ at: Project, closed: Bool) -> Path {
        Path { p in
            p.addLines(points.map { at($0.0, $0.1) })
            if closed { p.closeSubpath() }
        }
    }

    private func line(_ a: CGPoint, _ b: CGPoint) -> Path {
        Path { p in
            p.move(to: a)
            p.addLine(to: b)
        }
    }

    private func drawRiver(_ ctx: GraphicsContext, _ at: Project) {
        let river: [(Double, Double)] = [(24, 12), (22, 6), (24, 0), (21, -7), (23, -14), (20, -21), (24, -28),
                                         (30, -33), (33, -40), (41, -45), (48, -50), (57, -54), (62, -54)]
        let pts = river.map { at($0.0, $0.1) }
        var p = Path()
        p.move(to: pts[0])
        for i in 1..<pts.count - 1 {
            let mid = CGPoint(x: (pts[i].x + pts[i + 1].x) / 2, y: (pts[i].y + pts[i + 1].y) / 2)
            p.addQuadCurve(to: mid, control: pts[i])
        }
        ctx.stroke(p, with: .color(Color(hex: 0x24516E)), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
    }

    private func draw(_ a: Airspace, _ ctx: GraphicsContext, _ at: Project) {
        let p = path(a.shape, at, closed: true)
        ctx.fill(p, with: .color(a.color.opacity(0.10)))
        ctx.drawLayer { inner in
            inner.clip(to: p)
            inner.stroke(p, with: .color(a.color.opacity(0.30)), lineWidth: 12)
        }
        ctx.stroke(p, with: .color(a.color), lineWidth: 1.8)

        // Chart convention: upper limit over lower limit.
        let c = at(a.label.0, a.label.1)
        let box = CGRect(x: c.x - 40, y: c.y - 29, width: 80, height: 58)
        ctx.fill(Path(roundedRect: box, cornerRadius: 6), with: .color(Ink.bg.opacity(0.82)))
        let name = Text(verbatim: a.name).font(.system(size: 13, weight: .bold)).foregroundColor(a.color)
        ctx.draw(name, at: CGPoint(x: c.x, y: c.y - 18))
        ctx.draw(Text(verbatim: a.upper).font(.readout(14)).foregroundColor(Ink.text), at: CGPoint(x: c.x, y: c.y))
        ctx.stroke(line(CGPoint(x: c.x - 24, y: c.y + 9), CGPoint(x: c.x + 24, y: c.y + 9)),
                   with: .color(Ink.muted), lineWidth: 1)
        ctx.draw(Text(verbatim: a.lower).font(.readout(14)).foregroundColor(Ink.text), at: CGPoint(x: c.x, y: c.y + 18))
    }

    private func drawRoute(_ ctx: GraphicsContext, _ at: Project) {
        let pts = SampleFlight.points.map { ($0.x, $0.y) }
        let all = path(pts, at, closed: false)
        let round = { (w: CGFloat) in StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round) }
        ctx.stroke(all, with: .color(Ink.bg.opacity(0.75)), style: round(9))
        ctx.stroke(all, with: .color(track.isEmpty ? Ink.text : Ink.muted), style: round(track.isEmpty ? 4 : 2))
        if let activeLeg {
            ctx.stroke(path(Array(pts[activeLeg...activeLeg + 1]), at, closed: false), with: .color(Ink.route), style: round(6))
        }
        for p in SampleFlight.points where p.ident == "EICHE" {
            let c = at(p.x, p.y)
            let dot = Path(ellipseIn: CGRect(x: c.x - 7, y: c.y - 7, width: 14, height: 14))
            ctx.fill(dot, with: .color(Ink.bg))
            ctx.stroke(dot, with: .color(Ink.text), lineWidth: 3)
            label(p.ident, at: CGPoint(x: c.x, y: c.y + 22), ctx, Ink.text)
        }
    }

    /// Flown part solid green, remaining part of the recording dimmed.
    private func drawTrack(_ ctx: GraphicsContext, _ at: Project) {
        let index = track.firstIndex { hypot($0.x - ship.x, $0.y - ship.y) < 0.3 } ?? track.count - 1
        let style = StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round)
        ctx.stroke(path(track.map { ($0.x, $0.y) }, at, closed: false), with: .color(Ink.ok.opacity(0.35)), style: style)
        ctx.stroke(path(track[...index].map { ($0.x, $0.y) }, at, closed: false), with: .color(Ink.ok), style: style)
    }

    private func label(_ text: String, at p: CGPoint, _ ctx: GraphicsContext, _ color: Color, size: CGFloat = 15) {
        let t = ctx.resolve(Text(verbatim: text).font(.system(size: size, weight: .bold)).foregroundColor(color))
        let m = t.measure(in: CGSize(width: 200, height: 40))
        let box = CGRect(x: p.x - m.width / 2 - 5, y: p.y - m.height / 2 - 1, width: m.width + 10, height: m.height + 2)
        ctx.fill(Path(roundedRect: box, cornerRadius: 5), with: .color(Ink.bg.opacity(0.78)))
        ctx.draw(t, at: p)
    }

    private func draw(_ f: SampleFlight.Airfield, _ ctx: GraphicsContext, _ at: Project) {
        let c = at(f.x, f.y), r: CGFloat = f.controlled ? 13 : 10
        let isSelected = f.ident == selected
        let ring = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        if isSelected {
            let halo = CGRect(x: c.x - 22, y: c.y - 22, width: 44, height: 44)
            ctx.fill(Path(ellipseIn: halo), with: .color(Ink.touch.opacity(0.30)))
        }
        ctx.fill(ring, with: .color(isSelected ? Ink.touch : Ink.bg))
        ctx.stroke(ring, with: .color(Ink.touch), lineWidth: 2.5)
        let a = (f.runway - projection.rotation) * .pi / 180
        let dx = sin(a) * (r - 3), dy = -cos(a) * (r - 3)
        ctx.stroke(line(CGPoint(x: c.x - dx, y: c.y - dy), CGPoint(x: c.x + dx, y: c.y + dy)),
                   with: .color(isSelected ? Ink.bg : Ink.text), lineWidth: 4.5)
        // Parked aircraft covers the symbol, so its label moves further down.
        let covered = ship.groundSpeed == 0 && hypot(f.x - ship.x, f.y - ship.y) < 0.1
        label(f.ident, at: CGPoint(x: c.x, y: c.y + r + (covered ? 24 : 13)), ctx, Ink.text)
    }

    private func drawNavaid(_ ctx: GraphicsContext, _ at: Project) {
        let c = at(38, -24)
        var hex = Path()
        hex.addLines((0..<6).map { i in
            let a = Double(i) * .pi / 3
            return CGPoint(x: c.x + 13 * cos(a), y: c.y + 13 * sin(a))
        })
        hex.closeSubpath()
        ctx.fill(hex, with: .color(Ink.bg))
        ctx.stroke(hex, with: .color(activeLeg == 1 ? Ink.route : Ink.text), lineWidth: 3)
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - 3, y: c.y - 3, width: 6, height: 6)), with: .color(Ink.text))
        label("LND 113.45", at: CGPoint(x: c.x + 64, y: c.y - 8), ctx, activeLeg == 1 ? Ink.route : Ink.text)
    }

    private func drawShip(_ ctx: GraphicsContext, _ at: Project) {
        let t = ship.trueTrack * .pi / 180, c = at(ship.x, ship.y)
        if ship.groundSpeed > 0 && track.isEmpty {
            let nm = ship.groundSpeed / 6 // ten minutes ahead
            let tip = at(ship.x + sin(t) * nm, ship.y + cos(t) * nm)
            ctx.stroke(line(c, tip), with: .color(Ink.text), style: StrokeStyle(lineWidth: 2.5, dash: [7, 5]))
        }
        var plane = ctx
        plane.translateBy(x: c.x, y: c.y)
        plane.rotate(by: .degrees(ship.trueTrack - projection.rotation))
        let outline: [(Double, Double)] = [
            (0, -24), (5, -8), (25, 1), (25, 7), (4, 4), (3, 15), (10, 20), (10, 24),
            (-10, 24), (-10, 20), (-3, 15), (-4, 4), (-25, 7), (-25, 1), (-5, -8),
        ]
        var shape = Path()
        shape.addLines(outline.map { CGPoint(x: $0.0, y: $0.1) })
        shape.closeSubpath()
        plane.stroke(shape, with: .color(Ink.bg), style: StrokeStyle(lineWidth: 6, lineJoin: .round))
        plane.fill(shape, with: .color(Ink.text))
    }

    private func drawScale(_ ctx: GraphicsContext, _ size: CGSize) {
        guard size.width > 500 else { return }
        let w = 10 * projection.scale, y = size.height - 20, x = size.width - w - 20
        ctx.stroke(Path { p in
            p.move(to: CGPoint(x: x, y: y - 7))
            p.addLine(to: CGPoint(x: x, y: y))
            p.addLine(to: CGPoint(x: x + w, y: y))
            p.addLine(to: CGPoint(x: x + w, y: y - 7))
        }, with: .color(Ink.text), lineWidth: 2.5)
        label("10 NM", at: CGPoint(x: x + w / 2, y: y - 15), ctx, Ink.text, size: 14)
    }
}
