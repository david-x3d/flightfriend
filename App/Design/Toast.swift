import SwiftUI

/// Short confirmation at the bottom of the page. It goes away by itself.
struct Toast: Equatable {
    let id = UUID()
    let text: String
    var symbol = "checkmark.circle.fill"
    var color = Ink.ok
}

private struct ToastModifier: ViewModifier {
    @Binding var toast: Toast?
    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let toast {
                    Label { Text(verbatim: toast.text) } icon: { Image(systemName: toast.symbol).foregroundStyle(toast.color) }
                        .font(.headline).foregroundStyle(Ink.text).padding(.horizontal, 20).frame(minHeight: 52)
                        .glass(.capsule, tint: Ink.bg.opacity(0.55))
                        .padding(.horizontal, 16).padding(.bottom, 24)
                        .id(toast.id).transition(.move(edge: .bottom).combined(with: .opacity)).allowsHitTesting(false)
                }
            }
            .animation(.snappy, value: toast)
            .sensoryFeedback(trigger: toast) { _, new in new.map { $0.color == Ink.ok ? .success : .warning } }
            .task(id: toast?.id) {
                guard let toast else { return }
                AccessibilityNotification.Announcement(toast.text).post()
                try? await Task.sleep(for: .seconds(2.5))
                if !Task.isCancelled { self.toast = nil }
            }
    }
}

extension View {
    func toast(_ toast: Binding<Toast?>) -> some View { modifier(ToastModifier(toast: toast)) }
}
