import SwiftUI

struct VisionScreen: View {
    @State private var valid = Launch.state != "invalid"
    private let warns = Launch.state == "terrain"

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                if valid {
                    VisionScene(size: geo.size, ship: warns ? SampleFlight.nearTerrain : SampleFlight.cruising,
                                roll: warns ? 0 : -4, warns: warns)
                } else {
                    invalid.frame(width: geo.size.width, height: geo.size.height)
                }
            }
            status
        }
    }

    private var status: some View {
        HStack(spacing: 24) {
            item("svt_gps", "± " + Fmt.number(valid ? 6 : 480), "unit_m")
            item("svt_attitude", String(localized: valid ? "svt_stable" : "svt_unsure"), nil)
            Spacer(minLength: 0)
            Button { valid.toggle() } label: {
                Text(valid ? "svt_preview_invalid" : "svt_preview_valid")
                    .font(.system(size: 14, weight: .semibold)).multilineTextAlignment(.center)
                    .foregroundStyle(Ink.touch)
                    .padding(.horizontal, 14).frame(minHeight: 48)
                    .background(Ink.raised, in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 16)
        .background(Ink.panel)
    }

    private func item(_ label: LocalizedStringKey, _ value: String, _ unit: LocalizedStringKey?) -> some View {
        Readout(label: label, value: value, unit: unit, size: 20, color: valid ? Ink.ok : Ink.warning).fixedSize()
    }

    private var invalid: some View {
        ZStack {
            Color(hex: 0x14090A)
            Canvas { ctx, size in
                ctx.stroke(Path { p in
                    p.move(to: .zero)
                    p.addLine(to: CGPoint(x: size.width, y: size.height))
                    p.move(to: CGPoint(x: size.width, y: 0))
                    p.addLine(to: CGPoint(x: 0, y: size.height))
                }, with: .color(Ink.warning), lineWidth: 6)
            }
            VStack(spacing: 12) {
                Text("svt_invalid").font(.system(size: 56, weight: .heavy)).foregroundStyle(Ink.warning)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text("svt_invalid_reason").font(.system(size: 21, weight: .semibold))
                Text("svt_invalid_action").font(.system(size: 18)).foregroundStyle(Ink.muted)
            }
            .multilineTextAlignment(.center)
            .padding(28)
            .frame(maxWidth: 560)
            .background(Color(hex: 0x14090A), in: RoundedRectangle(cornerRadius: 16))
            .padding(16)
        }
    }
}

/// Terrain image and flight symbology share one pinhole camera so they line up.
private struct VisionScene: View {
    let size: CGSize
    let ship: SampleFlight.Aircraft
    let roll: Double
    let warns: Bool
    @State private var image: CGImage?

    private var narrow: Bool { size.width < size.height }
    private var fov: Double { narrow ? 58 : 62 }
    /// Oversized so that the rolled image still covers the corners.
    private var frame: CGSize {
        CGSize(width: size.width * 1.16, height: size.height * (narrow ? 1.10 : 1.24))
    }
    private var focal: Double { frame.width / 2 / tan(fov / 2 * .pi / 180) }

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1).resizable()
                    .frame(width: frame.width, height: frame.height)
                    .rotationEffect(.degrees(roll))
                    // Keep the oversized image from stretching the stack.
                    .frame(width: size.width, height: size.height)
            }
            Canvas { ctx, s in
                let c = CGPoint(x: s.width / 2, y: s.height / 2)
                var world = ctx
                world.translateBy(x: c.x, y: c.y)
                world.rotate(by: .degrees(roll))
                drawLadder(world)
                drawObjects(world)
                drawRollScale(ctx, c)
                drawAircraft(ctx, c)
            }
            Tape(value: ship.groundSpeed, step: 10, minor: 5, spacing: 5, trailing: false, title: "ab_gs", unit: "unit_kt")
                .frame(width: narrow ? 74 : 108).frame(maxWidth: .infinity, alignment: .leading)
            Tape(value: ship.altitude, step: 100, minor: 20, spacing: 0.5, trailing: true, title: "map_gps_alt", unit: "unit_ft")
                .frame(width: narrow ? 86 : 124).frame(maxWidth: .infinity, alignment: .trailing)
            trackBox.frame(maxHeight: .infinity, alignment: .top).padding(.top, 12)
            VStack(spacing: 12) {
                if warns {
                    HStack(spacing: 14) {
                        Image(systemName: "exclamationmark.triangle.fill")
                        Text("svt_terrain_ahead")
                    }
                    .font(.system(size: 32, weight: .heavy)).foregroundStyle(.white)
                    .padding(.horizontal, 24).padding(.vertical, 12)
                    .background(Color(hex: 0xC4211B), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white, lineWidth: 3))
                }
                legend
            }
            .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 16)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .onAppear(perform: render)
        .onChange(of: size) { render() }
    }

    private func render() {
        guard size.width > 0, size.height > 0 else { return }
        let w = 1400, h = Int(Double(w) * frame.height / frame.width)
        image = SampleImages.image(SampleTerrain.perspective(
            x: Float(ship.x), y: Float(ship.y), altitude: Float(ship.altitude),
            track: Float(ship.trueTrack), pitch: 0, fieldOfView: Float(fov), width: w, height: h))
    }

    private func project(_ x: Double, _ y: Double, _ feet: Double) -> CGPoint? {
        let dx = x - ship.x, dy = y - ship.y, t = ship.trueTrack * .pi / 180
        let ahead = dx * sin(t) + dy * cos(t), right = dx * cos(t) - dy * sin(t)
        guard ahead > 0.3 else { return nil }
        return CGPoint(x: focal * right / ahead, y: focal * (ship.altitude - feet) / (ahead * 6076))
    }

    private func ground(_ x: Double, _ y: Double) -> Double { Double(SampleTerrain.height(Float(x), Float(y))) }

    private func line(_ a: CGPoint, _ b: CGPoint) -> Path {
        Path { p in
            p.move(to: a)
            p.addLine(to: b)
        }
    }

    private func drawObjects(_ ctx: GraphicsContext) {
        let field = SampleFlight.airfields[2]
        let a = field.runway * .pi / 180, half = 0.42, side = 0.045, h = ground(field.x, field.y) + 20
        let sides: [(Double, Double)] = [(-half, -side), (half, -side), (half, side), (-half, side)]
        let corners = sides.compactMap { (l, w) in
            project(field.x + sin(a) * l + cos(a) * w, field.y + cos(a) * l - sin(a) * w, h)
        }
        if corners.count == 4, let foot = project(field.x, field.y, h) {
            var runway = Path()
            runway.addLines(corners)
            runway.closeSubpath()
            ctx.fill(runway, with: .color(Color(hex: 0x2A2E33)))
            ctx.stroke(runway, with: .color(Ink.text), lineWidth: 2)
            flag(field.ident, foot: foot, ctx)
        }
        // Obstacles: position and height above ground.
        for (x, y, agl) in [(31.9, -19.75, 1150.0), (32.35, -19.9, 900.0)] {
            let g = ground(x, y)
            guard let foot = project(x, y, g), let top = project(x, y, g + agl) else { continue }
            ctx.stroke(Path { p in
                p.move(to: CGPoint(x: foot.x - 7, y: foot.y))
                p.addLine(to: top)
                p.addLine(to: CGPoint(x: foot.x + 7, y: foot.y))
            }, with: .color(Ink.text), style: StrokeStyle(lineWidth: 3, lineJoin: .round))
            ctx.fill(Path(ellipseIn: CGRect(x: top.x - 5, y: top.y - 5, width: 10, height: 10)), with: .color(Ink.warning))
        }
    }

    private func flag(_ text: String, foot: CGPoint, _ ctx: GraphicsContext) {
        let top = CGPoint(x: foot.x, y: foot.y - 64)
        ctx.stroke(line(foot, top), with: .color(Ink.touch), lineWidth: 2)
        let t = ctx.resolve(Text(verbatim: text).font(.system(size: 16, weight: .bold)).foregroundColor(Ink.bg))
        let m = t.measure(in: CGSize(width: 200, height: 40))
        let box = CGRect(x: top.x - m.width / 2 - 7, y: top.y - 13, width: m.width + 14, height: 26)
        ctx.fill(Path(roundedRect: box, cornerRadius: 5), with: .color(Ink.touch))
        ctx.draw(t, at: top)
    }

    private func drawLadder(_ ctx: GraphicsContext) {
        let y = { (deg: Double) in -focal * tan(deg * .pi / 180) }
        ctx.stroke(line(CGPoint(x: -3000, y: 0), CGPoint(x: 3000, y: 0)), with: .color(Ink.text.opacity(0.85)), lineWidth: 2)
        for deg in stride(from: -10.0, through: 10, by: 2.5) where deg != 0 {
            let major = deg.truncatingRemainder(dividingBy: 5) == 0
            let half: CGFloat = major ? 58 : 26
            ctx.stroke(line(CGPoint(x: -half, y: y(deg)), CGPoint(x: half, y: y(deg))), with: .color(Ink.text), lineWidth: 2.5)
            if major {
                let t = Text(verbatim: Fmt.number(abs(deg))).font(.readout(16)).foregroundColor(Ink.text)
                ctx.draw(t, at: CGPoint(x: -half - 17, y: y(deg)))
                ctx.draw(t, at: CGPoint(x: half + 17, y: y(deg)))
            }
        }
    }

    private func triangle(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> Path {
        Path { p in
            p.addLines([a, b, c])
            p.closeSubpath()
        }
    }

    private func drawRollScale(_ ctx: GraphicsContext, _ c: CGPoint) {
        let r = min(size.width * 0.36, size.height * 0.36)
        let on = { (deg: Double, radius: Double) -> CGPoint in
            CGPoint(x: c.x + radius * sin(deg * .pi / 180), y: c.y - radius * cos(deg * .pi / 180))
        }
        let arc = Path { p in
            p.addArc(center: c, radius: r, startAngle: .degrees(-135), endAngle: .degrees(-45), clockwise: false)
        }
        ctx.stroke(arc, with: .color(Ink.text), lineWidth: 2.5)
        for deg in [-45.0, -30, -20, -10, 10, 20, 30, 45] {
            ctx.stroke(line(on(deg, r), on(deg, r + (abs(deg) == 30 ? 18 : 11))), with: .color(Ink.text), lineWidth: 2.5)
        }
        ctx.fill(triangle(on(0, r), on(-2.4, r + 15), on(2.4, r + 15)), with: .color(Ink.text))
        ctx.fill(triangle(on(roll, r - 2), on(roll - 2.6, r - 18), on(roll + 2.6, r - 18)), with: .color(Ink.text))
    }

    private func drawAircraft(_ ctx: GraphicsContext, _ c: CGPoint) {
        for s in [-1.0, 1.0] {
            var wing = Path()
            wing.addLines([CGPoint(x: c.x + s * 150, y: c.y), CGPoint(x: c.x + s * 92, y: c.y),
                           CGPoint(x: c.x + s * 92, y: c.y + 13)])
            ctx.stroke(wing, with: .color(Ink.bg), style: StrokeStyle(lineWidth: 11, lineJoin: .round))
            ctx.stroke(wing, with: .color(Ink.text), style: StrokeStyle(lineWidth: 6, lineJoin: .round))
        }
        // Flight path marker: where the aircraft is actually going.
        ctx.stroke(Path(ellipseIn: CGRect(x: c.x - 9, y: c.y - 9, width: 18, height: 18)), with: .color(Ink.ok), lineWidth: 3)
        ctx.stroke(line(CGPoint(x: c.x - 24, y: c.y), CGPoint(x: c.x - 9, y: c.y)), with: .color(Ink.ok), lineWidth: 3)
        ctx.stroke(line(CGPoint(x: c.x + 9, y: c.y), CGPoint(x: c.x + 24, y: c.y)), with: .color(Ink.ok), lineWidth: 3)
        ctx.stroke(line(CGPoint(x: c.x, y: c.y - 9), CGPoint(x: c.x, y: c.y - 20)), with: .color(Ink.ok), lineWidth: 3)
    }

    private var trackBox: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("ab_trk").font(.system(size: 14, weight: .semibold)).foregroundStyle(Ink.muted)
            Text(verbatim: Fmt.course(ship.magneticTrack)).font(.readout(30))
        }
        .padding(.horizontal, 14).padding(.vertical, 5)
        .background(Ink.bg.opacity(0.88), in: RoundedRectangle(cornerRadius: 10))
    }

    private var legend: some View {
        HStack(spacing: 16) {
            swatch(Ink.caution, "svt_legend_caution")
            swatch(Ink.warning, "svt_legend_warning")
        }
        .font(.system(size: 14, weight: .semibold))
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(Ink.bg.opacity(0.85), in: RoundedRectangle(cornerRadius: 8))
    }

    private func swatch(_ color: Color, _ label: LocalizedStringKey) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 14, height: 14)
            Text(label).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

private struct Tape: View {
    let value: Double, step: Double, minor: Double, spacing: Double
    let trailing: Bool
    let title: LocalizedStringKey, unit: LocalizedStringKey

    var body: some View {
        ZStack {
            Canvas { ctx, size in
                let mid = size.height / 2, edge = trailing ? 0 : size.width, dir: CGFloat = trailing ? 1 : -1
                var tick = max(0, ((value - mid / spacing) / minor).rounded(.up) * minor)
                while tick < value + mid / spacing {
                    let y = mid - (tick - value) * spacing
                    let major = abs(tick.truncatingRemainder(dividingBy: step)) < 0.01
                    ctx.stroke(Path { p in
                        p.move(to: CGPoint(x: edge, y: y))
                        p.addLine(to: CGPoint(x: edge + dir * (major ? 14 : 8), y: y))
                    }, with: .color(Ink.text), lineWidth: 2)
                    if major {
                        ctx.draw(Text(verbatim: Fmt.number(tick)).font(.readout(18, .medium)).foregroundColor(Ink.text),
                                 at: CGPoint(x: edge + dir * 21, y: y), anchor: trailing ? .leading : .trailing)
                    }
                    tick += minor
                }
            }
            .background(Ink.bg.opacity(0.60))
            Text(verbatim: Fmt.number(value))
                .font(.readout(32, .bold)).lineLimit(1).minimumScaleFactor(0.6)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity).frame(height: 54)
                .background(Ink.bg)
                .overlay(Rectangle().stroke(Ink.text, lineWidth: 2))
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(title).font(.system(size: 14, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                Text(unit).font(.system(size: 13)).foregroundStyle(Ink.muted)
            }
            .padding(.vertical, 9).padding(.horizontal, 4)
            .frame(maxWidth: .infinity).background(Ink.bg)
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}
