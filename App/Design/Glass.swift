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

/// The system glass turns almost opaque on large areas, so sheets use the thinnest blur with a bright glass edge.
private struct SheetGlass: View {
    var body: some View {
        Rectangle().fill(.ultraThinMaterial)
            .overlay {
                RoundedRectangle(cornerRadius: 32, style: .continuous)
                    .strokeBorder(.white.opacity(0.2), lineWidth: 1)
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
