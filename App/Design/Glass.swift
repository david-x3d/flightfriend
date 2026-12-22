import SwiftUI

private struct IsInSheetKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// Sheets bring their own glass, so pages inside them draw no backdrop.
    var isInSheet: Bool {
        get { self[IsInSheetKey.self] }
        set { self[IsInSheetKey.self] = newValue }
    }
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

    /// Every sheet uses this, so all of them look the same and open at full size.
    func glassSheet() -> some View {
        clipShape(.rect(cornerRadius: 32, style: .continuous)).environment(\.isInSheet, true).presentationSizing(.page).presentationCornerRadius(32).presentationBackground { SheetGlass() }
    }
}

/// Frosted glass, dark enough that map labels behind a sheet never mix with its text.
private struct SheetGlass: View {
    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                Color.clear.glassEffect(.regular.tint(Ink.bg.opacity(0.72)), in: .rect(cornerRadius: 32))
            } else {
                Rectangle().fill(.regularMaterial)
            }
        }
        .ignoresSafeArea()
    }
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

/// Plain background of every page.
struct Backdrop: View {
    var body: some View { Ink.bg.ignoresSafeArea().accessibilityHidden(true) }
}

/// The interface tint is white, which would hide the knob of a switch that is on.
struct GreenSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration).toggleStyle(.switch).tint(Ink.ok)
    }
}
