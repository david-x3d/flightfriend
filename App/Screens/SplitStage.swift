import SwiftUI

/// Puts the map and the 3D view together. The 3D view glides in over the map while the map makes room, until both lock.
///
/// Both always reach the edges of the screen, so nothing black shows at any time. The map keeps its size while
/// it moves and takes its final size once it has arrived, because resizing it in every frame would stutter.
/// Its center stays at the same place on the screen, so the change is not visible.
struct SplitStage<MapPane: View, Controls: View, Vision: View>: View {
    let isSplit: Bool
    let isWide: Bool
    @ViewBuilder let map: () -> MapPane
    @ViewBuilder let controls: () -> Controls
    /// Gets the part of its edges that the status bar and the tab bar cover.
    @ViewBuilder let vision: (EdgeInsets) -> Vision

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    /// 0: only the map, 1: both.
    @State private var progress = 0.0
    @State private var isSettled = false
    @State private var isRevealed = false
    @State private var isReady = false
    @State private var glow = 0.0
    @State private var contacts = 0

    var body: some View {
        GeometryReader { safe in
            let edges = safe.safeAreaInsets
            // The stage covers the whole screen. Inside, moving views would lose their way under the bars.
            GeometryReader { g in stage(g.size, edges) }.ignoresSafeArea()
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: contacts)
        .onChange(of: isSplit, initial: true) { move() }
    }

    private func stage(_ size: CGSize, _ edges: EdgeInsets) -> some View {
        // Where both meet: the middle of the area between the bars.
        let line = isWide ? size.width / 2 : (size.height + edges.top - edges.bottom) / 2
        let rest = (isWide ? size.width : size.height) - line
        let mapSize = isWide ? CGSize(width: line, height: size.height) : CGSize(width: size.width, height: line)
        return ZStack(alignment: .topLeading) {
            map()
                .frame(width: isSettled ? mapSize.width : size.width, height: isSettled ? mapSize.height : size.height)
                .modifier(Slide(progress: progress, from: 0, to: isSettled ? 0 : -rest / 2, isWide: isWide))
            if isSplit || progress > 0 {
                let covered = EdgeInsets(top: isWide ? edges.top : 0, leading: isWide ? 0 : edges.leading, bottom: edges.bottom, trailing: edges.trailing)
                vision(covered)
                    .frame(width: isWide ? rest : size.width, height: isWide ? size.height : rest)
                    .overlay { cover }
                    .modifier(DockingEdge(progress: progress, isWide: isWide))
                    .modifier(Slide(progress: progress, from: line + rest, to: line, isWide: isWide))
                seam.position(x: isWide ? line : size.width / 2, y: isWide ? size.height / 2 : line)
            }
            controls().modifier(ControlFrame(progress: progress, size: size, rest: rest, edges: edges, isWide: isWide))
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
    }

    /// Hides the 3D view until it has docked, because its terrain may still load.
    private var cover: some View {
        ZStack {
            Ink.bg
            Image(systemName: "mountain.2.fill").font(.system(size: 64, weight: .semibold)).foregroundStyle(.white.opacity(0.35))
        }
        .opacity(isRevealed ? 0 : 1).allowsHitTesting(false).accessibilityHidden(true)
    }

    /// Light that runs along the edge when both parts touch.
    private var seam: some View {
        ZStack {
            Rectangle().fill(.white.opacity(0.35)).frame(width: isWide ? 2 : nil, height: isWide ? nil : 2).opacity(isSettled ? 1 : 0)
            Capsule().fill(.white).frame(width: isWide ? 4 : nil, height: isWide ? nil : 4)
                .shadow(color: .white, radius: 14).shadow(color: Ink.route.opacity(0.9), radius: 30)
                .scaleEffect(x: isWide ? 1 : 1.2 - glow, y: isWide ? 1.2 - glow : 1).opacity(glow)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func move() {
        let isFirst = !isReady
        isReady = true
        if let frozen = Demo.splitProgress { progress = frozen; return }
        guard !isFirst || Demo.sheet == "split", !reducesMotion else {
            progress = isSplit ? 1 : 0
            isSettled = isSplit
            isRevealed = isSplit
            return
        }
        isSettled = false
        if isSplit {
            withAnimation(.smooth(duration: 0.6)) { progress = 1 } completion: {
                if isSplit { isSettled = true }
            }
            // By now only a sliver is left to go.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.48) {
                guard isSplit else { return }
                contacts += 1
                glow = 1
                withAnimation(.easeOut(duration: 0.7)) { glow = 0 }
                withAnimation(.easeOut(duration: 0.4)) { isRevealed = true }
            }
        } else {
            glow = 0
            withAnimation(.smooth(duration: 0.5)) { progress = 0 } completion: {
                if !isSplit { isRevealed = false }
            }
        }
    }
}

private struct Slide: ViewModifier, Animatable {
    var progress: Double
    let from: Double
    let to: Double
    let isWide: Bool
    var animatableData: Double { get { progress } set { progress = newValue } }

    func body(content: Content) -> some View {
        let distance = from + (to - from) * progress
        content.offset(x: isWide ? distance : 0, y: isWide ? 0 : distance)
    }
}

/// On the way the leading edge is round and casts a shadow on the map. It becomes straight when it docks.
private struct DockingEdge: ViewModifier, Animatable {
    var progress: Double
    let isWide: Bool
    var animatableData: Double { get { progress } set { progress = newValue } }

    func body(content: Content) -> some View {
        let away = 1 - min(1, max(0, progress)), radius = 60 * min(1, away * 2)
        content
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: radius, bottomLeadingRadius: isWide ? radius : 0, topTrailingRadius: isWide ? 0 : radius, style: .continuous))
            .shadow(color: .black.opacity(0.6 * min(1, away * 4)), radius: 24)
    }
}

/// The part of the screen that belongs to the map, without the bars.
private struct ControlFrame: ViewModifier, Animatable {
    var progress: Double
    let size: CGSize
    let rest: Double
    let edges: EdgeInsets
    let isWide: Bool
    var animatableData: Double { get { progress } set { progress = newValue } }

    func body(content: Content) -> some View {
        let p = min(1, max(0, progress))
        content
            .padding(EdgeInsets(top: edges.top, leading: edges.leading, bottom: edges.bottom * (isWide ? 1 : 1 - p), trailing: edges.trailing * (isWide ? 1 - p : 1)))
            .frame(width: size.width - (isWide ? rest * p : 0), height: size.height - (isWide ? 0 : rest * p))
    }
}
