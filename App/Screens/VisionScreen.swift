import FlightCore
import SwiftUI

struct VisionScreen: View {
    @Environment(AppModel.self) private var model
    /// Next to the map, which then shows the alerts for both.
    var isSplit = false
    /// Space for the bars, when the view around it already covers the whole screen.
    var insets = EdgeInsets()
    @State private var isVisible = false

    /// Turning needs 60 to look smooth. Straight ahead hardly anything moves, half is enough and saves power.
    private var framesPerSecond: Int { !model.power.isSaving && (model.location.isMoving || model.simulator != nil) ? 60 : 30 }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            // Stays in place while the position is invalid. Building it again takes long.
            TerrainView(isPaused: !isVisible || invalidReason != nil, framesPerSecond: framesPerSecond, isSharp: !model.power.isSaving).ignoresSafeArea()
            if let reason = invalidReason { InvalidView(reason: reason) } else {
                TimelineView(.animation(minimumInterval: 1 / Double(framesPerSecond), paused: !isVisible)) { context in
                    if let view = model.viewpoint(at: context.date) {
                        FlightDisplay(view: view, verticalSpeed: model.verticalSpeed ?? 0, progress: model.progress)
                    }
                }
                .padding(insets).allowsHitTesting(false).accessibilityElement().accessibilityLabel(Text("tab_vision"))
                VStack {
                    if !isSplit { MapAlerts(isVision: true).padding(.top, 84) }
                    Spacer()
                    HStack(alignment: .bottom) {
                        Spacer()
                        if model.simulator == nil, model.hasReceiverAttitude { Chip(text: "AHRS", color: Ink.ok) }
                        else if model.simulator != nil || Demo.isOn { Chip(text: "SIM", color: Ink.caution) }
                    }.padding(14)
                }.padding(insets)
            }
        }
        .onAppear { isVisible = true; model.location.startMotion() }
        .onDisappear { isVisible = false; model.location.stopMotion() }
    }

    enum Reason { case noPosition, poorPosition, notLevel, unreliableAttitude }

    private var invalidReason: Reason? {
        switch model.positionState {
        case .simulated: return nil
        case .good: break
        case .poor: return .poorPosition
        default: return .noPosition
        }
        if !model.hasReceiverAttitude, !model.location.hasAttitude { return .notLevel }
        return model.isAttitudePlausible ? nil : .unreliableAttitude
    }
}

/// Large crossed-out display. A frozen or guessed picture would be worse than none.
private struct InvalidView: View {
    @Environment(AppModel.self) private var model
    let reason: VisionScreen.Reason
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Canvas { c, s in
                var p = Path()
                p.move(to: .zero); p.addLine(to: CGPoint(x: s.width, y: s.height))
                p.move(to: CGPoint(x: s.width, y: 0)); p.addLine(to: CGPoint(x: 0, y: s.height))
                c.stroke(p, with: .color(Ink.warning), lineWidth: 5)
            }.ignoresSafeArea().accessibilityHidden(true)
            VStack(spacing: 14) {
                Text("svt_invalid").font(.largeTitle.weight(.heavy)).foregroundStyle(Ink.warning)
                Text(message).font(.title3).multilineTextAlignment(.center)
                if reason == .notLevel || reason == .unreliableAttitude { Text("svt_level_help").font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                if model.result != nil {
                    Button("sim_start", systemImage: "play.fill") { model.startSimulation() }.glassButton().controlSize(.large)
                }
            }
            .padding(28).frame(maxWidth: 460).background(.black, in: .rect(cornerRadius: 20)).padding()
        }
    }
    private var message: LocalizedStringKey {
        switch reason {
        case .noPosition: "svt_no_position"
        case .poorPosition: "svt_poor_position"
        case .notLevel: "svt_not_level"
        case .unreliableAttitude: "svt_attitude"
        }
    }
}

/// Instrument overlay: attitude, speed, altitude, heading and flight path.
private struct FlightDisplay: View {
    let view: AppModel.Viewpoint
    let verticalSpeed: Double
    let progress: RouteProgress?
    private var fix: Fix { view.fix }
    private var attitude: Attitude { view.attitude ?? Attitude(pitch: 0, bank: 0) }
    private var variation: Double { view.variation }

    var body: some View {
        let u = Units.now
        Canvas { c, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let scale = size.height / 2 / tan(Double(VisionCamera.verticalFOV) / 2) // points per unit tangent
            attitudeLayer(c, center, scale)
            tape(c, size, value: fix.groundSpeed.map(u.speed.scale.show), step: u.speed == .kilometers ? 20 : 10, pixels: 3.4 / u.speed.scale.factor, onRight: false, label: "GS " + u.speed.rawValue)
            tape(c, size, value: u.altitude.scale.show(fix.altitudeFt), step: u.altitude == .feet ? 100 : 50, pixels: 0.34 / u.altitude.scale.factor, onRight: true, label: "ALT " + u.altitude.rawValue)
            heading(c, size)
        }
    }

    private func text(_ s: String, _ size: CGFloat, _ color: Color = .white) -> Text {
        Text(verbatim: s).font(.system(size: size, weight: .bold)).monospacedDigit().foregroundStyle(color)
    }

    private func stroke(_ c: GraphicsContext, _ p: Path, _ color: Color, _ width: CGFloat) {
        c.stroke(p, with: .color(.black.opacity(0.6)), lineWidth: width + 2.5)
        c.stroke(p, with: .color(color), lineWidth: width)
    }

    private func attitudeLayer(_ c: GraphicsContext, _ center: CGPoint, _ scale: Double) {
        // Everything stays between the tapes and below the heading, also in a small view.
        let radius = max(40, min(158, center.x - 104, center.y - 88))
        var ladder = c
        ladder.clip(to: Path(CGRect(x: center.x - radius, y: center.y - radius + 18, width: radius * 2, height: radius * 2 - 36)))
        ladder.translateBy(x: center.x, y: center.y)
        ladder.rotate(by: .degrees(-attitude.bank))
        for degree in stride(from: -30, through: 30, by: 5) {
            let y = -tan((Double(degree) - attitude.pitch) * .pi / 180) * scale
            let half: CGFloat = degree == 0 ? radius : degree % 10 == 0 ? 46 : 22
            var p = Path()
            p.move(to: CGPoint(x: -half, y: y)); p.addLine(to: CGPoint(x: half, y: y))
            stroke(ladder, p, .white, degree == 0 ? 2.5 : 2)
            if degree != 0, degree % 10 == 0 {
                for x in [-62.0, 62] { ladder.draw(text("\(abs(degree))", 13), at: CGPoint(x: x, y: y)) }
            }
        }
        // Bank scale.
        var arc = Path()
        for a in [-60, -45, -30, -20, -10, 0, 10, 20, 30, 45, 60] {
            let r = Double(a) * .pi / 180, long: CGFloat = a % 30 == 0 ? 15 : 9
            arc.move(to: CGPoint(x: center.x + sin(r) * radius, y: center.y - cos(r) * radius))
            arc.addLine(to: CGPoint(x: center.x + sin(r) * (radius + long), y: center.y - cos(r) * (radius + long)))
        }
        stroke(c, arc, .white, 2)
        var pointer = c
        pointer.translateBy(x: center.x, y: center.y)
        pointer.rotate(by: .degrees(-attitude.bank))
        var tri = Path()
        tri.addLines([CGPoint(x: 0, y: -radius + 2), CGPoint(x: -8, y: -radius + 16), CGPoint(x: 8, y: -radius + 16)])
        tri.closeSubpath()
        pointer.fill(tri, with: .color(.white))

        // Flight path marker: where the aircraft is really going.
        if let gs = fix.groundSpeed, gs > 30 {
            let path = atan2(verticalSpeed / 60, gs * 1.68781) * 180 / .pi, dy = -tan((path - attitude.pitch) * .pi / 180) * scale
            let b = -attitude.bank * .pi / 180, p = CGPoint(x: center.x - sin(b) * dy, y: center.y + cos(b) * dy)
            var m = Path(ellipseIn: CGRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18))
            m.move(to: CGPoint(x: p.x - 9, y: p.y)); m.addLine(to: CGPoint(x: p.x - 22, y: p.y))
            m.move(to: CGPoint(x: p.x + 9, y: p.y)); m.addLine(to: CGPoint(x: p.x + 22, y: p.y))
            m.move(to: CGPoint(x: p.x, y: p.y - 9)); m.addLine(to: CGPoint(x: p.x, y: p.y - 18))
            stroke(c, m, Ink.ok, 2.5)
        }
        // Fixed aircraft symbol.
        var wings = Path()
        for s in [-1.0, 1] {
            wings.move(to: CGPoint(x: center.x + s * radius * 0.7, y: center.y))
            wings.addLine(to: CGPoint(x: center.x + s * radius * 0.32, y: center.y))
            wings.addLine(to: CGPoint(x: center.x + s * radius * 0.32, y: center.y + 12))
        }
        stroke(c, wings, Ink.caution, 5)
        c.fill(Path(CGRect(x: center.x - 4, y: center.y - 4, width: 8, height: 8)), with: .color(Ink.caution))
    }

    private func tape(_ c: GraphicsContext, _ size: CGSize, value: Double?, step: Int, pixels: CGFloat, onRight: Bool, label: String) {
        let w: CGFloat = 82, h = min(340, size.height * 0.55)
        let box = CGRect(x: onRight ? size.width - w - 10 : 10, y: (size.height - h) / 2, width: w, height: h)
        c.fill(Path(roundedRect: box, cornerRadius: 10), with: .color(.black.opacity(0.5)))
        // On its own plate: the sky behind it is too bright for small text.
        c.fill(Path(roundedRect: CGRect(x: box.minX, y: box.minY - 26, width: w, height: 22), cornerRadius: 7), with: .color(.black.opacity(0.5)))
        c.draw(text(label, 13), at: CGPoint(x: box.midX, y: box.minY - 15))
        if let value {
            var inner = c
            inner.clip(to: Path(roundedRect: box, cornerRadius: 10))
            let range = Double(h / 2 / pixels)
            for t in stride(from: Int((value - range) / Double(step)) * step, through: Int(value + range) + step, by: step) where t >= 0 || onRight {
                let y = box.midY - CGFloat(Double(t) - value) * pixels
                var tick = Path()
                let x = onRight ? box.minX : box.maxX
                tick.move(to: CGPoint(x: x, y: y)); tick.addLine(to: CGPoint(x: x + (onRight ? 8 : -8), y: y))
                inner.stroke(tick, with: .color(.white), lineWidth: 2)
                if t % (step * 2) == 0 { inner.draw(text("\(t)", 15), at: CGPoint(x: box.midX + (onRight ? 5 : -5), y: y)) }
            }
        }
        let pointer = CGRect(x: box.minX - 2, y: box.midY - 19, width: w + 4, height: 38)
        c.fill(Path(roundedRect: pointer, cornerRadius: 6), with: .color(.black))
        c.stroke(Path(roundedRect: pointer, cornerRadius: 6), with: .color(.white), lineWidth: 2)
        c.draw(text(value.map { String(Int(($0 / (onRight ? 10 : 1)).rounded()) * (onRight ? 10 : 1)) } ?? "– –", 23), at: CGPoint(x: pointer.midX, y: pointer.midY))
        if onRight {
            let vs = Fmt.verticalSpeed(verticalSpeed)
            c.draw(text((verticalSpeed >= 25 ? "+" : "") + vs.value + " " + vs.unit, 14), at: CGPoint(x: box.midX, y: box.maxY + 14))
        }
    }

    private func heading(_ c: GraphicsContext, _ size: CGSize) {
        let w = min(520, size.width - 24), box = CGRect(x: (size.width - w) / 2, y: 10, width: w, height: 40), pixels: CGFloat = 5
        c.fill(Path(roundedRect: box, cornerRadius: 10), with: .color(.black.opacity(0.5)))
        guard let track = view.direction.map({ Geo.normalize($0 - variation) }) else {
            c.draw(text("HDG – –", 20), at: CGPoint(x: box.midX, y: box.midY))
            return
        }
        let plate = CGRect(x: box.minX, y: box.maxY + 4, width: 44, height: 22)
        c.fill(Path(roundedRect: plate, cornerRadius: 7), with: .color(.black.opacity(0.5)))
        c.draw(text(view.isTrack ? "TRK" : "HDG", 13), at: CGPoint(x: plate.midX, y: plate.midY))
        var inner = c
        inner.clip(to: Path(roundedRect: box, cornerRadius: 10))
        let range = Int(w / 2 / pixels) + 10
        for d in stride(from: Int(track / 10) * 10 - range / 10 * 10, through: Int(track) + range, by: 10) {
            let x = box.midX + CGFloat(Double(d) - track) * pixels, n = ((d % 360) + 360) % 360
            let names = [0: "N", 90: "E", 180: "S", 270: "W"]
            var tick = Path()
            tick.move(to: CGPoint(x: x, y: box.maxY)); tick.addLine(to: CGPoint(x: x, y: box.maxY - 6))
            inner.stroke(tick, with: .color(.white), lineWidth: 2)
            if n % 30 == 0 { inner.draw(text(names[n] ?? "\(n / 10)", 15), at: CGPoint(x: x, y: box.midY - 3)) }
        }
        if let progress {
            let x = box.midX + CGFloat(Geo.difference(Geo.normalize(progress.next.trueBearing - variation), track)) * pixels
            var bug = Path()
            bug.addLines([CGPoint(x: x, y: box.maxY - 1), CGPoint(x: x - 9, y: box.maxY - 13), CGPoint(x: x + 9, y: box.maxY - 13)])
            bug.closeSubpath()
            inner.fill(bug, with: .color(Ink.route))
        }
        let pointer = CGRect(x: box.midX - 34, y: box.minY - 2, width: 68, height: 34)
        c.fill(Path(roundedRect: pointer, cornerRadius: 6), with: .color(.black))
        c.stroke(Path(roundedRect: pointer, cornerRadius: 6), with: .color(.white), lineWidth: 2)
        c.draw(text(Fmt.course(track), 20), at: CGPoint(x: pointer.midX, y: pointer.midY))
        if let progress {
            c.draw(text("\(progress.next.ident)  \(Fmt.dist(progress.next.distance))", 15, Ink.route), at: CGPoint(x: box.midX, y: box.maxY + 14))
        }
    }
}
