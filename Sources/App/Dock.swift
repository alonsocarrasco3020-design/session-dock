import AppKit
import SwiftUI

enum Edge4: String, CaseIterable {
    case right, left, top, bottom
    var vertical: Bool { self == .left || self == .right }
    var label: String {
        switch self {
        case .right: return "Derecha"
        case .left: return "Izquierda"
        case .top: return "Arriba"
        case .bottom: return "Abajo"
        }
    }
    /// Flecha hacia el borde (achicar) o hacia adentro (agrandar).
    func arrow(outward: Bool) -> String {
        switch self {
        case .right: return outward ? "chevron.right" : "chevron.left"
        case .left: return outward ? "chevron.left" : "chevron.right"
        case .top: return outward ? "chevron.up" : "chevron.down"
        case .bottom: return outward ? "chevron.down" : "chevron.up"
        }
    }
}

/// Forma y flechas según el lugar. Sin borde (nil), el panel flota: se abre hacia abajo.
extension Optional where Wrapped == Edge4 {
    var vertical: Bool { self?.vertical ?? true }
    func arrow(outward: Bool) -> String { self?.arrow(outward: outward) ?? (outward ? "chevron.up" : "chevron.down") }
    var shape: UnevenRoundedRectangle {
        func r(_ touching: Edge4...) -> CGFloat { self.map(touching.contains) == true ? 0 : 14 }
        return UnevenRoundedRectangle(topLeadingRadius: r(.left, .top), bottomLeadingRadius: r(.left, .bottom),
                                      bottomTrailingRadius: r(.right, .bottom), topTrailingRadius: r(.right, .top))
    }
}

/// Lugar del panel: pegado a un borde o flotando.
struct DockPlace: Equatable {
    var edge: Edge4? = .right
    var along = 0.5            // pegado: centro a lo largo del borde (0 a 1)
    var x = 0.5, y = 0.5       // flotando: esquina superior izquierda (0 a 1), donde están los puntitos

    static let snap: CGFloat = 28      // a esta distancia se pega
    static let release: CGFloat = 48   // a esta distancia se suelta

    func frame(size: NSSize, in a: NSRect) -> NSRect {
        func clamp(_ v: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat { max(lo, min(v, max(lo, hi))) }
        var o = edge == nil
            ? NSPoint(x: a.minX + a.width * x, y: a.minY + a.height * y - size.height)
            : NSPoint(x: a.minX + a.width * along - size.width / 2, y: a.minY + a.height * along - size.height / 2)
        o.x = clamp(o.x, a.minX, a.maxX - size.width)
        o.y = clamp(o.y, a.minY, a.maxY - size.height)
        switch edge {
        case .right: o.x = a.maxX - size.width
        case .left: o.x = a.minX
        case .top: o.y = a.maxY - size.height
        case .bottom: o.y = a.minY
        case nil: break
        }
        return NSRect(origin: o, size: size)
    }

    /// Nuevo lugar al arrastrar la esquina superior izquierda hasta `corner`.
    /// `size` da el tamaño que tendría el panel en cada borde.
    func dragged(to corner: NSPoint, in a: NSRect, size: (Edge4?) -> NSSize) -> DockPlace {
        func distance(_ e: Edge4) -> CGFloat {
            switch e {
            case .right: return a.maxX - (corner.x + size(e).width)
            case .left: return corner.x - a.minX
            case .top: return a.maxY - corner.y
            case .bottom: return corner.y - size(e).height - a.minY
            }
        }
        let best = Edge4.allCases.min { distance($0) < distance($1) }!
        var next = self
        if let e = edge, distance(e) < Self.release {
            // Ya pegado: cambia de borde solo con ventaja clara, para no parpadear en las esquinas.
            if distance(best) < distance(e) - 24 { next.edge = best }
        } else {
            next.edge = distance(best) < Self.snap ? best : nil
        }
        func unit(_ v: CGFloat) -> Double { min(1, max(0, v)) }
        if let e = next.edge {
            let s = size(e)
            next.along = e.vertical ? unit((corner.y - s.height / 2 - a.minY) / a.height)
                                    : unit((corner.x + s.width / 2 - a.minX) / a.width)
        } else {
            next.x = unit((corner.x - a.minX) / a.width)
            next.y = unit((corner.y - a.minY) / a.height)
        }
        return next
    }
}

/// macOS ignora el cursor de una app que no está activa, y este panel nunca se activa.
/// Función interna de macOS: si un día falta, solo se pierde la mano.
enum BackgroundCursor {
    static func enable() {
        let here = UnsafeMutableRawPointer(bitPattern: -2)   // RTLD_DEFAULT
        guard let main = dlsym(here, "CGSMainConnectionID"), let set = dlsym(here, "CGSSetConnectionProperty") else { return }
        typealias Main = @convention(c) () -> Int32
        typealias Set = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        let id = unsafeBitCast(main, to: Main.self)()
        _ = unsafeBitCast(set, to: Set.self)(id, id, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }
}

/// Los puntitos para arrastrar el panel.
struct Grip: View {
    @ObservedObject var store: Store
    var horizontal = false
    var body: some View {
        let layout = horizontal ? AnyLayout(HStackLayout(spacing: 3)) : AnyLayout(VStackLayout(spacing: 3))
        let pair = horizontal ? AnyLayout(VStackLayout(spacing: 3)) : AnyLayout(HStackLayout(spacing: 3))
        layout {
            ForEach(0..<3, id: \.self) { _ in
                pair { ForEach(0..<2, id: \.self) { _ in Circle().frame(width: 3, height: 3) } }
            }
        }
        .foregroundStyle(.secondary)
        .opacity(store.locked ? 0.35 : 1)
        .frame(width: 24, height: 24)
        .overlay { GripMouse(store: store) }
        .help(store.locked ? "Posición bloqueada. Se desbloquea en opciones" : "Arrastra para mover el panel")
        .accessibilityHidden(true)   // sin mouse: menú de opciones, Posición
    }
}

private struct GripMouse: NSViewRepresentable {
    let store: Store
    func makeNSView(context: Context) -> GripMouseView { GripMouseView(store: store) }
    func updateNSView(_ v: GripMouseView, context: Context) {}
}

final class GripMouseView: NSView {
    static var pointer: () -> NSPoint = { NSEvent.mouseLocation }   // las pruebas lo reemplazan
    private let store: Store
    init(store: Store) { self.store = store; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.activeAlways, .cursorUpdate, .mouseEnteredAndExited], owner: self))
    }
    /// Al despegarse, los puntitos se rehacen y llegan avisos de entrada y salida: el arrastre manda.
    private func hover() { (store.dragging ? NSCursor.closedHand : store.locked ? .arrow : .openHand).set() }
    override func cursorUpdate(with event: NSEvent) { hover() }
    override func mouseEntered(with event: NSEvent) { hover() }
    override func mouseExited(with event: NSEvent) { (store.dragging ? NSCursor.closedHand : .arrow).set() }

    /// Sigue el mouse en un bucle propio: al cambiar de borde esta vista se rehace y dejaría de recibir eventos.
    override func mouseDown(with event: NSEvent) {
        if store.locked { return }
        let store = self.store, window = self.window
        NSCursor.closedHand.set()
        store.beginDrag(at: Self.pointer())
        while let e = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .distantFuture,
                                      inMode: .eventTracking, dequeue: true) {
            store.drag(to: Self.pointer())
            NSCursor.closedHand.set()
            if e.type == .leftMouseUp { break }
        }
        store.endDrag()
        NSCursor.openHand.set()
        // Cuando el panel ya se acomodó: mano si el mouse sigue sobre los puntitos, flecha si no.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            guard !store.dragging, let window, let content = window.contentView else { return }
            let p = window.convertPoint(fromScreen: Self.pointer())
            let over = content.hitTest(content.superview?.convert(p, from: nil) ?? p) is GripMouseView
            (over ? NSCursor.openHand : .arrow).set()
        }
    }
}
