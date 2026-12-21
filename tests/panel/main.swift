// Prueba el panel real con sesiones simuladas: bordes, arrastre e imágenes. La corre scripts/test_panel.sh.
import AppKit

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok   " : "FALLA", what); if !ok { failures += 1 } }
func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
func find(_ v: NSView) -> GripMouseView? { v as? GripMouseView ?? v.subviews.lazy.compactMap(find).first }

let out = CommandLine.arguments[1]
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
for k in ["edge", "along", "x", "y", "screen", "dismissed", "locked", "keepOpened", "kept"] { UserDefaults.standard.removeObject(forKey: k) }
let d = AppDelegate()
app.finishLaunching()
d.applicationDidFinishLaunching(Notification(name: .init("prueba")))
let store = d.store, panel = d.panel!, a = store.area
spin(0.6)
check(panel.frame.maxX == a.maxX && abs(panel.frame.midY - a.midY) < 1, "parte al centro del borde derecho")

func shoot(_ name: String) {
    let v = panel.contentView!
    v.layoutSubtreeIfNeeded()
    let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
    v.cacheDisplay(in: v.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
    // Con PANTALLA=1, además captura esta ventana tal como se ve (pide permiso de grabación de pantalla).
    if ProcessInfo.processInfo.environment["PANTALLA"] == "1" {
        let c = Process()
        c.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        c.arguments = ["-x", "-o", "-l\(panel.windowNumber)", "\(out)/real-\(name).png"]
        try! c.run(); c.waitUntilExit()
    }
}
/// Arrastra con eventos de mouse simulados, sin mover el mouse real.
func drag(_ points: [NSPoint]) {
    let grip = find(panel.contentView!)!
    let start = panel.convertPoint(toScreen: grip.convert(NSPoint(x: grip.bounds.midX, y: grip.bounds.midY), to: nil))
    var path = [start] + points + [points.last!]
    GripMouseView.pointer = { path.count > 1 ? path.removeFirst() : path[0] }
    func ev(_ t: NSEvent.EventType, _ p: NSPoint) -> NSEvent {
        NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }
    for (i, p) in points.enumerated() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05 * Double(i + 1)) { app.postEvent(ev(.leftMouseDragged, p), atStart: false) }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05 * Double(points.count + 2)) { app.postEvent(ev(.leftMouseUp, points.last!), atStart: false) }
    panel.sendEvent(ev(.leftMouseDown, panel.convertPoint(fromScreen: start)))   // pasa por la búsqueda real del control
    spin(0.5)
    // Bloqueado nadie consume estos eventos: que no terminen el arrastre siguiente.
    while app.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: nil, inMode: .default, dequeue: true) != nil {}
}
func touches(_ e: Edge4) -> Bool {
    let f = panel.frame
    guard a.insetBy(dx: -0.5, dy: -0.5).contains(f) else { return false }
    switch e {
    case .right: return f.maxX == a.maxX
    case .left: return f.minX == a.minX
    case .top: return f.maxY == a.maxY
    case .bottom: return f.minY == a.minY
    }
}
let mid = NSPoint(x: a.midX, y: a.midY)
let stops: [(Edge4, [NSPoint])] = [
    (.top, [NSPoint(x: a.maxX - 60, y: a.maxY - 60), NSPoint(x: a.midX, y: a.maxY - 5)]),
    (.left, [NSPoint(x: a.minX + 60, y: a.maxY - 100), NSPoint(x: a.minX + 5, y: a.midY)]),
    (.bottom, [NSPoint(x: a.minX + 60, y: a.minY + 40), NSPoint(x: a.midX, y: a.minY + 5)]),
    (.right, [NSPoint(x: a.maxX - 40, y: a.minY + 60), NSPoint(x: a.maxX - 5, y: a.minY + 200)]),
]
for big in [false, true] {
    store.expanded = big
    spin(0.6)
    for (e, path) in stops {
        drag(path)
        check(store.place.edge == e && touches(e) && !store.dragging, "arrastre \(big ? "agrandado" : "achicado") hasta \(e.label)")
        shoot("\(big ? "abierto" : "cerrado")-\(e.rawValue)")
    }
}
store.expanded = false
spin(0.6)
drag([NSPoint(x: a.maxX - 2, y: a.minY + 8)])
check(store.place.edge == .right && touches(.right) && panel.frame.minY == a.minY, "no se sale de la pantalla")
check(Store().place == store.place && store.place != DockPlace(), "recuerda el lugar en un borde")

// Flotando
drag([NSPoint(x: a.maxX - 200, y: a.midY), mid])
check(store.place.edge == nil && abs(panel.frame.minX - mid.x) < 25 && abs(panel.frame.maxY - mid.y) < 25, "se suelta y queda donde lo dejas")
shoot("cerrado-libre")
check(Store().place == store.place, "recuerda el lugar flotando")
let corner = NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
store.expanded = true
spin(0.6)
check(abs(panel.frame.minX - corner.x) < 1 && abs(panel.frame.maxY - max(corner.y, a.minY + panel.frame.height)) < 1, "se agranda desde los puntitos")
shoot("abierto-libre")
drag([NSPoint(x: a.minX + 80, y: a.maxY - 100)])
check(store.place.edge == nil, "agrandado también flota")
store.expanded = false
spin(0.6)
drag([NSPoint(x: a.maxX - 5, y: a.minY + 45)])
check(a.insetBy(dx: -0.5, dy: -0.5).contains(panel.frame), "cerca de una esquina no se sale")

// Imán: se pega a 28 puntos y se suelta a 48
let box: (Edge4?) -> NSSize = { $0.vertical ? NSSize(width: 34, height: 124) : NSSize(width: 124, height: 34) }
func right(_ gap: CGFloat, from e: Edge4?) -> Edge4? {
    DockPlace(edge: e).dragged(to: NSPoint(x: a.maxX - 34 - gap, y: a.midY), in: a, size: box).edge
}
check(right(40, from: nil) == nil && right(20, from: nil) == .right, "se pega solo al acercarse")
check(right(40, from: .right) == .right && right(60, from: .right) == nil, "se suelta al alejarlo")
check(DockPlace(edge: .right).dragged(to: NSPoint(x: a.maxX - 44, y: a.maxY - 2), in: a, size: box).edge == .right, "no parpadea en la esquina")
store.move(to: .left)
spin(0.6)
check(touches(.left), "menú Posición")

// Posición bloqueada
let before = panel.frame
store.locked = true
spin(0.2)
drag([mid])
check(panel.frame == before && !store.dragging, "bloqueado no se mueve")
check(Store().locked, "recuerda el bloqueo")
store.locked = false
spin(0.2)
drag([mid])
check(panel.frame != before, "desbloqueado se mueve")

// Cursor: lo que macOS muestra de verdad, con la app en segundo plano
func shows(_ c: NSCursor) -> Bool { spin(0.2); return NSCursor.currentSystem?.hotSpot == c.hotSpot && NSCursor.currentSystem?.image.size == c.image.size }
let over = NSEvent.enterExitEvent(with: .cursorUpdate, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                                  context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!
find(panel.contentView!)!.cursorUpdate(with: over)
check(!app.isActive && shows(.openHand), "mano sobre los puntitos")
NSCursor.arrow.set()

// La mano sigue cerrada aunque los puntitos se rehagan al despegarse
func look() -> Data? { NSCursor.currentSystem?.image.tiffRepresentation }
let closed = NSCursor.closedHand.image.tiffRepresentation, opened = NSCursor.openHand.image.tiffRepresentation
store.move(to: .right)
spin(0.6)
var looks: [Data?] = []
for i in 1...5 {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05 * Double(i) + 0.02) {
        guard store.dragging, let g = find(panel.contentView!) else { return }
        g.mouseExited(with: over); g.cursorUpdate(with: over)
        looks.append(look())
        g.mouseExited(with: over)
        looks.append(look())
    }
}
drag([NSPoint(x: a.maxX - 30, y: a.midY), NSPoint(x: a.maxX - 120, y: a.midY), NSPoint(x: a.maxX - 250, y: a.midY), mid, mid])
spin(0.4)
check(store.place.edge == nil && looks.count >= 6 && looks.allSatisfy { $0 == closed }, "mano cerrada al despegarse (\(looks.count) miradas)")
check(look() == opened, "mano abierta al soltarlo")
NSCursor.arrow.set()

// Mantener al abrir. s1 es de la app de escritorio (se mira con lastFocusedAt); s3 no.
let claude = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SESSION_DOCK_CLAUDE_DIR"]!).appendingPathComponent("local_s1.json")
func focus(_ t: Double) {
    let j: [String: Any] = ["sessionId": "local_s1", "cliSessionId": "s1", "title": "", "cwd": "/p/app-movil", "lastFocusedAt": t * 1000]
    try! JSONSerialization.data(withJSONObject: j).write(to: claude)
    spin(6.6)   // la app relee estos datos cada 5 s
}
func item(_ id: String) -> Item? { store.pending.first { $0.id == id } }
check(store.keepOpened, "mantener viene activado")
try! RecordFile.save(Record(sessionId: "s3", state: .done, cwd: "/p/api-pagos", message: "Listo.",
                            updatedAt: Date().timeIntervalSince1970 - 60, entrypoint: "cli"))
store.refresh()
store.open(item("s3")!)
store.refresh()
check(item("s3") != nil, "tocarla no la quita")
focus(0)
check(item("local_s1") != nil, "sin mirar está en la lista")
focus(Date().timeIntervalSince1970)
check(item("local_s1") != nil, "mirarla en Claude no la quita")
let again = Store()
again.refresh()
check(again.pending.contains { $0.id == "local_s1" }, "sigue después de reiniciar")
store.dismiss(item("s3")!)
check(item("s3") == nil, "✓ la quita")
store.keepOpened = false
check(item("local_s1") == nil, "sin la opción, lo mirado se quita")
store.keepOpened = true
check(item("local_s1") == nil, "al reactivarla no vuelve lo ya visto")
exit(failures == 0 ? 0 : 1)
