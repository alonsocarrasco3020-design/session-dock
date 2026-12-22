import SwiftUI

/// Avisa si el mouse está encima. Zona propia porque este panel nunca se activa y el hover normal depende de eso.
private struct HoverArea: NSViewRepresentable {
    @Binding var over: Bool
    func makeNSView(context: Context) -> HoverAreaView { HoverAreaView() }
    func updateNSView(_ v: HoverAreaView, context: Context) { v.changed = { if over != $0 { over = $0 } } }
}

final class HoverAreaView: NSView {
    var changed: (Bool) -> Void = { _ in }
    override init(frame: NSRect) {
        super.init(frame: frame)
        clipsToBounds = true   // sin esto, el área visible abarca todo el panel
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }   // los clics pasan al botón
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        // La lista pudo moverse bajo un mouse quieto: se vuelve a mirar.
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            self.changed(self.visibleRect.contains(self.convert(window.mouseLocationOutsideOfEventStream, from: nil)))
        }
    }
    override func mouseEntered(with event: NSEvent) { changed(true) }
    override func mouseExited(with event: NSEvent) { changed(false) }
}

/// Fondo que se marca al pasar el mouse y más al presionar.
struct Feedback: ViewModifier {
    var tint: Color = .primary
    var radius: CGFloat = 6
    var rest = 0.0
    var shrink: CGFloat = 1
    var pressed = false
    @State private var over = false
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        content
            .background(tint.opacity(pressed ? 0.34 : over ? 0.16 : rest), in: RoundedRectangle(cornerRadius: radius))
            .background { HoverArea(over: $over) }
            .scaleEffect(pressed && !still ? shrink : 1)
            // Se marca al instante y se borra de a poco: así se nota también un clic rápido.
            .animation(pressed ? nil : .easeOut(duration: 0.2), value: pressed)
            .animation(.easeOut(duration: 0.1), value: over)
    }
}

struct FeedbackStyle: ButtonStyle {
    var tint: Color = .primary
    var radius: CGFloat = 6
    var rest = 0.0
    var shrink: CGFloat = 1
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(Feedback(tint: tint, radius: radius, rest: rest, shrink: shrink, pressed: configuration.isPressed))
    }
}

/// Icono con zona de clic cómoda.
struct IconLabel: View {
    let name: String
    var body: some View { Image(systemName: name).frame(width: 26, height: 24).contentShape(Rectangle()) }
}
