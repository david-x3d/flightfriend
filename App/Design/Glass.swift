import SwiftUI

extension EnvironmentValues {
    /// Sheets bring their own glass, so pages inside them draw no backdrop.
    @Entry var isInSheet = false
}

extension View {
    /// Liquid Glass on iOS 26, blurred material before.
    @ViewBuilder func glass<S: InsettableShape>(_ shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            background((tint ?? .clear), in: shape).background(.ultraThinMaterial, in: shape)
                .overlay { shape.strokeBorder(.white.opacity(0.14)) }
        }
    }

    @ViewBuilder func glassButton(prominent: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            if prominent { buttonStyle(.glassProminent).foregroundStyle(Ink.bg) } else { buttonStyle(.glass) }
        } else {
            if prominent { buttonStyle(.borderedProminent).foregroundStyle(Ink.bg) } else { buttonStyle(.bordered) }
        }
    }

    /// Shows the backdrop, or the glass of the sheet, behind a list, form or scroll view.
    func glassPage() -> some View { modifier(GlassPage()) }

    /// Row fill for lists on glass.
    func glassRows() -> some View { listRowBackground(Rectangle().fill(.white.opacity(0.075))) }

    /// Every sheet uses this, so all of them look the same. The system only gives glass to partly open
    /// sheets on iPhone, so `full` sheets and all sheets on iPad bring their own.
    @ViewBuilder func glassSheet(full: Bool = false) -> some View {
        if #available(iOS 26.0, *), !full, UIDevice.current.userInterfaceIdiom == .phone {
            environment(\.isInSheet, true)
        } else {
            environment(\.isInSheet, true).presentationCornerRadius(32).presentationBackground { SheetGlass() }
        }
    }
}

/// Trial: one of several looks, picked by a launch argument.
private struct SheetGlass: View {
    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                switch UserDefaults.standard.integer(forKey: "glass") {
                case 1: Color.clear.glassEffect(.clear, in: .rect(cornerRadius: 32))
                case 2: Color.clear.glassEffect(.clear.tint(Ink.bg.opacity(0.45)), in: .rect(cornerRadius: 32))
                case 3: Ink.bg.opacity(0.6).overlay { edge }
                default: SoftBlur().overlay(Ink.bg.opacity(0.4)).overlay { edge }
                }
            } else {
                Rectangle().fill(.ultraThinMaterial)
            }
        }
        .ignoresSafeArea()
    }
    private var edge: some View {
        RoundedRectangle(cornerRadius: 32, style: .continuous)
            .strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
    }
}

/// A system blur stopped part way, which keeps shapes and colours behind it recognisable.
private struct SoftBlur: UIViewRepresentable {
    final class BlurView: UIVisualEffectView {
        private var animator: UIViewPropertyAnimator?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            animator?.stopAnimation(true)
            animator = nil
            guard window != nil else { return }
            effect = nil
            let a = UIViewPropertyAnimator(duration: 1, curve: .linear) { [weak self] in self?.effect = UIBlurEffect(style: .dark) }
            a.pausesOnCompletion = true
            a.fractionComplete = 0.25
            animator = a
        }
        deinit { animator?.stopAnimation(true) }
    }
    func makeUIView(context: Context) -> BlurView { BlurView(effect: nil) }
    func updateUIView(_ view: BlurView, context: Context) {}
}

private struct GlassPage: ViewModifier {
    @Environment(\.isInSheet) private var isInSheet
    func body(content: Content) -> some View {
        content.scrollContentBackground(.hidden).background { if !isInSheet { Backdrop() } }
    }
}

/// Lets neighbouring glass shapes blend and share one rendering pass.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder let content: Content
    var body: some View {
        if #available(iOS 26.0, *) { GlassEffectContainer(spacing: spacing) { content } } else { content }
    }
}

/// Dark night-sky colors. Glass needs something behind it to show depth.
struct Backdrop: View {
    var body: some View {
        MeshGradient(width: 3, height: 3,
                     points: [[0, 0], [0.5, 0], [1, 0], [0, 0.45], [0.6, 0.5], [1, 0.4], [0, 1], [0.5, 1], [1, 1]],
                     colors: [Color(hex: 0x0D2A3D), Color(hex: 0x0E1D33), Color(hex: 0x1B1A3A),
                              Color(hex: 0x0A1722), Color(hex: 0x10303F), Color(hex: 0x141830),
                              Color(hex: 0x080C11), Color(hex: 0x0B1620), Color(hex: 0x0D2433)])
            .ignoresSafeArea().accessibilityHidden(true)
    }
}
