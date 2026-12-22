import SwiftUI

/// Puts the map and the 3D view together. Both lift off like cards, glide toward each other, touch and lock.
///
/// The map keeps its size while it moves and only takes half the space once it has arrived. Resizing a map
/// in every frame would stutter. Its center stays at the same place on the screen, so the change is not visible.
struct SplitStage<MapPane: View, Controls: View, Vision: View>: View {
    let isSplit: Bool
    let isWide: Bool
    /// The map underneath, without controls. Gets whether it has its final half size.
    @ViewBuilder let map: (Bool) -> MapPane
    @ViewBuilder let controls: () -> Controls
    @ViewBuilder let vision: () -> Vision

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    /// 0: only the map, 1: both.
    @State private var progress = 0.0
    @State private var isSettled = false
    @State private var isReady = false
    @State private var glow = 0.0
    @State private var contacts = 0

    var body: some View {
        GeometryReader { g in
            let half = isWide ? CGSize(width: g.size.width / 2, height: g.size.height) : CGSize(width: g.size.width, height: g.size.height / 2)
            ZStack(alignment: .topLeading) {
                map(isSettled)
                    .frame(width: isSettled ? half.width : g.size.width, height: isSettled ? half.height : g.size.height)
                    .modifier(PaneMotion(progress: progress, travel: isSettled ? 0 : -0.25, size: g.size, isWide: isWide, edges: g.safeAreaInsets))
                if isSplit || progress > 0 {
                    vision()
                        .frame(width: half.width, height: half.height)
                        .overlay { cover }
                        .modifier(PaneMotion(progress: progress, travel: -0.5, size: g.size, isWide: isWide, edges: g.safeAreaInsets))
                        .offset(x: isWide ? g.size.width : 0, y: isWide ? 0 : g.size.height)
                    seam.position(x: isWide ? half.width : g.size.width / 2, y: isWide ? g.size.height / 2 : half.height)
                }
                controls().modifier(PaneFrame(progress: progress, size: g.size, isWide: isWide))
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
        }
        .background { Color.black.ignoresSafeArea() }
        .sensoryFeedback(.impact(weight: .medium), trigger: contacts)
        .onChange(of: isSplit, initial: true) { move() }
    }

    /// Hides the 3D view until it has docked, because its terrain may still load.
    private var cover: some View {
        ZStack {
            Ink.bg.ignoresSafeArea()
            Image(systemName: "mountain.2.fill").font(.system(size: 64, weight: .semibold)).foregroundStyle(.white.opacity(0.35))
        }
        .opacity(isSettled ? 0 : 1).animation(.easeOut(duration: 0.45), value: isSettled).allowsHitTesting(false).accessibilityHidden(true)
    }

    /// Light that runs along the edge when both parts touch.
    private var seam: some View {
        ZStack {
            Rectangle().fill(.white.opacity(0.35)).frame(width: isWide ? 2 : nil, height: isWide ? nil : 2).opacity(isSettled ? 1 : 0)
            Capsule().fill(.white).frame(width: isWide ? 4 : nil, height: isWide ? nil : 4)
                .shadow(color: .white, radius: 14).shadow(color: Ink.route.opacity(0.9), radius: 30)
                .scaleEffect(x: isWide ? 1 : 1.2 - glow, y: isWide ? 1.2 - glow : 1).opacity(glow)
        }
        .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }

    private func move() {
        let isFirst = !isReady
        isReady = true
        if let frozen = Demo.splitProgress { progress = frozen; return }
        guard !isFirst || Demo.sheet == "split", !reducesMotion else {
            progress = isSplit ? 1 : 0
            isSettled = isSplit
            return
        }
        isSettled = false
        if isSplit {
            withAnimation(.spring(duration: 0.75, bounce: 0.18)) { progress = 1 } completion: {
                guard isSplit else { return }
                isSettled = true
            }
            // The spring first reaches the middle after about half its time.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) {
                guard isSplit else { return }
                contacts += 1
                glow = 1
                withAnimation(.easeOut(duration: 0.7)) { glow = 0 }
            }
        } else {
            glow = 0
            withAnimation(.smooth(duration: 0.5)) { progress = 0 }
        }
    }
}

/// Moves a pane by `travel` times the full size. On the way it is a little smaller and has round corners.
private struct PaneMotion: ViewModifier, Animatable {
    var progress: Double
    let travel: Double
    let size: CGSize
    let isWide: Bool
    let edges: EdgeInsets
    var animatableData: Double { get { progress } set { progress = newValue } }

    func body(content: Content) -> some View {
        let lift = sin(.pi * min(1, max(0, progress)))
        content
            .clipShape(PaneShape(radius: 44 * lift, edges: edges))
            .scaleEffect(1 - 0.09 * lift)
            .offset(x: isWide ? size.width * travel * progress : 0, y: isWide ? 0 : size.height * travel * progress)
    }
}

/// The part of the screen that belongs to the map and its controls.
private struct PaneFrame: ViewModifier, Animatable {
    var progress: Double
    let size: CGSize
    let isWide: Bool
    var animatableData: Double { get { progress } set { progress = newValue } }

    func body(content: Content) -> some View {
        let part = 1 - 0.5 * min(1, max(0, progress))
        content.frame(width: isWide ? size.width * part : size.width, height: isWide ? size.height : size.height * part)
    }
}

/// Includes the area behind the status bar, which lies outside of the frame.
private struct PaneShape: Shape {
    let radius: CGFloat
    let edges: EdgeInsets
    func path(in rect: CGRect) -> Path {
        let full = CGRect(x: rect.minX - edges.leading, y: rect.minY - edges.top, width: rect.width + edges.leading + edges.trailing, height: rect.height + edges.top + edges.bottom)
        return Path(roundedRect: full, cornerRadius: radius, style: .continuous)
    }
}
