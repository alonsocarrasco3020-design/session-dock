import SwiftUI

/// Anillo punteado con una luz que recorre los puntos mientras Claude trabaja (muestra 3 de muestras/anillo.html).
/// Usa Core Animation: lo dibuja el sistema y la app casi no gasta CPU.
struct Spinner: NSViewRepresentable {
    var color: NSColor

    func makeNSView(context: Context) -> SpinnerView { SpinnerView(color: color) }
    func updateNSView(_ v: SpinnerView, context: Context) {}
}

final class SpinnerView: NSView {
    private static let count = 12
    private static let period = 1.6
    private let dots = (0..<count).map { _ in CALayer() }

    init(color: NSColor) {
        super.init(frame: .zero)
        wantsLayer = true
        for d in dots {
            d.backgroundColor = color.cgColor
            layer?.addSublayer(d)
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(animate),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }   // los clics pasan a la fila

    override func layout() {
        super.layout()
        let size = min(bounds.width, bounds.height), dot = size * 0.13
        let up: CGFloat = layer?.contentsAreFlipped() == true ? -1 : 1   // para avanzar siempre como un reloj
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, d) in dots.enumerated() {
            let a = CGFloat(i) / CGFloat(Self.count) * 2 * .pi
            d.bounds = CGRect(x: 0, y: 0, width: dot, height: dot)
            d.cornerRadius = dot / 2
            d.position = CGPoint(x: bounds.midX + size * 0.42 * sin(a), y: bounds.midY + up * size * 0.42 * cos(a))
        }
        CATransaction.commit()
    }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); animate() }

    @objc private func animate() {
        // Respeta "Reducir movimiento" de macOS: queda el anillo quieto.
        let still = window == nil || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        for (i, d) in dots.enumerated() {
            d.removeAllAnimations()
            if still { continue }
            let a = CAKeyframeAnimation(keyPath: "opacity")
            a.values = [1, 0.2, 0.2]
            a.keyTimes = [0, 0.6, 1]
            a.duration = Self.period
            a.timeOffset = Self.period * (1 - Double(i) / Double(Self.count))
            a.repeatCount = .infinity
            a.isRemovedOnCompletion = false
            d.add(a, forKey: "ola")
        }
    }
}
