import AppKit
import AVFoundation

struct Item: Identifiable, Equatable {
    var id: String
    var state: SessionState
    var project: String
    var title: String
    var message: String
    var since: Double
    var hostSessionId: String?
    var bundleId: String?
}

/// Datos que la app de Claude guarda de cada sesión (formato interno, puede cambiar).
struct DesktopSession {
    var hostId: String, cliId: String, title: String, cwd: String, recap: String
    var archived: Bool, focusedAt: Double, turnEndedAt: Double
}

final class DesktopIndex {
    private var cache: [URL: (Date, DesktopSession)] = [:]
    private let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SESSION_DOCK_CLAUDE_DIR"]
        ?? NSHomeDirectory() + "/Library/Application Support/Claude/claude-code-sessions")

    func scan() -> [DesktopSession] {
        let fm = FileManager.default
        guard let en = fm.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey],
                                     options: [.skipsHiddenFiles]) else { return [] }
        var next: [URL: (Date, DesktopSession)] = [:]
        for case let u as URL in en {
            if en.level > 3 { en.skipDescendants(); continue }
            guard u.lastPathComponent.hasPrefix("local_"), u.pathExtension == "json",
                  let m = try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  m.timeIntervalSinceNow > -7 * 86400 else { continue }
            if let c = cache[u], c.0 == m { next[u] = c; continue }
            guard let d = try? Data(contentsOf: u),
                  let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let host = j["sessionId"] as? String else { continue }
            func ms(_ k: String) -> Double { (j[k] as? Double ?? 0) / 1000 }
            next[u] = (m, DesktopSession(
                hostId: host, cliId: j["cliSessionId"] as? String ?? "", title: j["title"] as? String ?? "",
                cwd: j["cwd"] as? String ?? "",
                recap: (j["turnWrapUp"] as? [String: Any])?["description"] as? String ?? "",
                archived: j["isArchived"] as? Bool ?? false,
                focusedAt: ms("lastFocusedAt"), turnEndedAt: ms("lastTurnEdgeAt")))
        }
        cache = next
        return next.values.map { $0.1 }
    }
}

final class Store: ObservableObject {
    @Published var pending: [Item] = []
    @Published var working: [Item] = []
    @Published var expanded = false
    @Published var muted = UserDefaults.standard.bool(forKey: "muted") {
        didSet { UserDefaults.standard.set(muted, forKey: "muted"); if muted { voice.stopSpeaking(at: .immediate) } }
    }

    /// Con la posición bloqueada, los puntitos no mueven el panel.
    @Published var locked = UserDefaults.standard.bool(forKey: "locked") {
        didSet { UserDefaults.standard.set(locked, forKey: "locked") }
    }
    /// Lo terminado sigue en la lista aunque abras la sesión: solo se quita con ✓ o al responder.
    @Published var keepOpened = UserDefaults.standard.object(forKey: "keepOpened") as? Bool ?? true {
        didSet { UserDefaults.standard.set(keepOpened, forKey: "keepOpened"); refresh() }
    }

    @Published var place = Store.savedPlace()
    /// Pantalla donde está el panel. Si se desconecta, vuelve a la principal.
    private var screenId = UserDefaults.standard.object(forKey: "screen") as? UInt32
    private(set) var dragging = false
    private var grab = NSPoint.zero   // de la mano a la esquina superior izquierda

    private let index = DesktopIndex()
    private let voice = AVSpeechSynthesizer()
    private let start = Date().timeIntervalSince1970
    private var dismissed = UserDefaults.standard.dictionary(forKey: "dismissed") as? [String: Double] ?? [:]
    /// Avisos que ya estuvieron en la lista sin mirar. Evita que vuelvan sesiones antiguas ya vistas.
    private var kept = UserDefaults.standard.dictionary(forKey: "kept") as? [String: Double] ?? [:]
    private var spoken: [String: (since: Double, count: Int, last: Double)] = [:]
    private var collapseAt: Double?
    private var mouseAtOpen = NSPoint.zero
    /// Marco actual del panel en la pantalla.
    var panelFrame: () -> NSRect = { .zero }
    /// ¿Estás mirando la app de Claude? Entonces ni el panel se abre solo ni la voz habla.
    var claudeInFront: () -> Bool = {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.anthropic.claudefordesktop"
    }
    private var desktop: [DesktopSession] = []
    private var scannedAt = 0.0
    private var timer: Timer?

    static let grace = 3.0            // deja que se resuelvan solos los avisos fugaces
    static let remindEvery = 600.0
    static let maxVoice = 3

    func run() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func refresh() {
        let now = Date().timeIntervalSince1970
        if now - scannedAt >= 5 { desktop = index.scan(); scannedAt = now }
        let byHost = Dictionary(desktop.map { ($0.hostId, $0) }, uniquingKeysWith: { a, _ in a })
        let byCli = Dictionary(desktop.map { ($0.cliId, $0) }, uniquingKeysWith: { a, _ in a })
        let files = (try? FileManager.default.contentsOfDirectory(at: Paths.sessions, includingPropertiesForKeys: nil)) ?? []
        let records = files.filter { $0.pathExtension == "json" }
            .compactMap { RecordFile.load($0.deletingPathExtension().lastPathComponent) }

        // Una sesión de escritorio puede cambiar de id interno: vale el registro más nuevo.
        var latest: [String: (Record, DesktopSession?)] = [:]
        for r in records {
            let d = r.hostSessionId.flatMap { byHost[$0] } ?? byCli[r.sessionId]
            let key = d?.hostId ?? r.hostSessionId ?? r.sessionId
            if let e = latest[key], e.0.updatedAt >= r.updatedAt { continue }
            latest[key] = (r, d)
        }

        var wait: [Item] = [], work: [Item] = [], keep: [String: Double] = [:]
        /// ¿Va en la lista? Lo ya mirado solo sigue si estaba antes y la opción está activa.
        func stays(_ key: String, _ since: Double, seen: Bool) -> Bool {
            if seen && !(keepOpened && kept[key] == since) { return false }
            if keepOpened { keep[key] = since }
            if seen { hush(key, since, now) }
            return true
        }
        for (key, (r, d)) in latest {
            if d?.archived == true { continue }
            let item = Item(id: key, state: r.state, project: r.project, title: d?.title ?? "", message: r.message,
                            since: r.updatedAt, hostSessionId: d?.hostId ?? r.hostSessionId, bundleId: r.bundleId)
            if r.state == .working {
                if now - r.updatedAt < 6 * 3600 { work.append(item) }
                continue
            }
            if now - r.updatedAt > 7 * 86400 || (dismissed[key] ?? 0) >= r.updatedAt { continue }
            if !r.state.needsAnswer, !stays(key, r.updatedAt, seen: (d?.focusedAt ?? 0) > r.updatedAt + 1) { continue }
            if now - r.updatedAt >= Self.grace { wait.append(item) }
        }
        // Sesiones que terminaron sin leer antes de que existieran los hooks.
        for d in desktop where latest[d.hostId] == nil && !d.archived
            && now - d.turnEndedAt < 86400 && d.turnEndedAt < start && (dismissed[d.hostId] ?? 0) < d.turnEndedAt
            && stays(d.hostId, d.turnEndedAt, seen: d.focusedAt >= d.turnEndedAt) {
            wait.append(Item(id: d.hostId, state: .done, project: (d.cwd as NSString).lastPathComponent, title: d.title,
                             message: d.recap, since: d.turnEndedAt, hostSessionId: d.hostId,
                             bundleId: "com.anthropic.claudefordesktop"))
        }
        if keep != kept { kept = keep; UserDefaults.standard.set(kept, forKey: "kept") }
        let rank: [SessionState: Int] = [.permission: 0, .question: 0, .error: 1, .done: 2, .working: 3]
        wait.sort { (rank[$0.state]!, -$0.since) < (rank[$1.state]!, -$1.since) }
        work.sort { $0.since > $1.since }

        let known = Dictionary(pending.map { ($0.id, $0.since) }, uniquingKeysWith: { a, _ in a })
        let fresh = wait.filter { $0.since >= start && known[$0.id] != $0.since }
        if wait != pending { pending = wait }
        if work != working { working = work }

        if !fresh.isEmpty, !expanded, !claudeInFront() { expanded = true; mouseAtOpen = NSEvent.mouseLocation; collapseAt = now + 8 }
        if let c = collapseAt, now >= c {
            // Un mouse quieto donde apareció el panel no cuenta: solo si lo moviste sobre él.
            let m = NSEvent.mouseLocation
            if m != mouseAtOpen, panelFrame().contains(m) { collapseAt = now + 4 } else { expanded = false; collapseAt = nil }
        }
        announce(now)
    }

    /// Ya la abriste: sigue en la lista, pero la voz no insiste.
    private func hush(_ id: String, _ since: Double, _ now: Double) {
        spoken[id] = (since: since, count: Self.maxVoice, last: now)
    }

    private func announce(_ now: Double) {
        spoken = spoken.filter { k, _ in pending.contains { $0.id == k } }
        // Si ya estás en Claude, los contadores del panel bastan.
        if muted || claudeInFront() { return }
        var phrases: [String] = []
        for i in pending where i.since >= start {
            var s = (since: i.since, count: 0, last: 0.0)
            if let old = spoken[i.id], old.since == i.since { s = old }
            if s.count >= Self.maxVoice || now - s.last < Self.remindEvery { continue }
            phrases.append(Self.phrase(i, again: s.count > 0))
            s.count += 1; s.last = now
            spoken[i.id] = s
        }
        guard !phrases.isEmpty else { return }
        let u = AVSpeechUtterance(string: phrases.joined(separator: " "))
        u.voice = AVSpeechSynthesisVoice(language: "es-MX") ?? AVSpeechSynthesisVoice(language: "es-ES")
        voice.speak(u)
    }

    static func phrase(_ i: Item, again: Bool) -> String {
        let name = i.project.replacingOccurrences(of: "[-_]", with: " ", options: .regularExpression)
        let what: String
        switch i.state {
        case .permission: what = "necesita tu permiso."
        case .question: what = "tiene una pregunta para ti."
        case .error: what = "se detuvo por un error."
        default: what = again ? "sigue esperando que la revises." : "terminó."
        }
        return "\(name) \(what)"
    }

    func toggle() { collapseAt = nil; expanded.toggle() }

    // MARK: Lugar en la pantalla

    private static func id(_ s: NSScreen) -> UInt32? {
        (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
    var area: NSRect {
        (NSScreen.screens.first { Self.id($0) == screenId } ?? NSScreen.screens.first)?.visibleFrame ?? .zero
    }

    func beginDrag(at p: NSPoint) {
        dragging = true
        collapseAt = nil
        let f = panelFrame()
        grab = NSPoint(x: f.minX - p.x, y: f.maxY - p.y)
    }

    func drag(to p: NSPoint) {
        if let s = NSScreen.screens.first(where: { $0.frame.contains(p) }) { screenId = Self.id(s) }
        let a = area
        guard a.width > 0, a.height > 0 else { return }
        let next = place.dragged(to: NSPoint(x: p.x + grab.x, y: p.y + grab.y), in: a, size: size)
        if next != place { place = next }
    }

    func endDrag() {
        dragging = false
        savePlace()
    }

    func move(to e: Edge4) {
        collapseAt = nil
        place = DockPlace(edge: e, along: 0.5)
        savePlace()
    }

    private func savePlace() {
        let d = UserDefaults.standard
        d.set(place.edge?.rawValue ?? "free", forKey: "edge")
        d.set(place.along, forKey: "along")
        d.set(place.x, forKey: "x")
        d.set(place.y, forKey: "y")
        if let screenId { d.set(Int(screenId), forKey: "screen") }
    }

    private static func savedPlace() -> DockPlace {
        let d = UserDefaults.standard
        func n(_ k: String) -> Double { d.object(forKey: k) as? Double ?? 0.5 }
        let e = d.string(forKey: "edge")
        return DockPlace(edge: e == "free" ? nil : Edge4(rawValue: e ?? "") ?? .right, along: n("along"), x: n("x"), y: n("y"))
    }

    /// Tamaño del panel según su contenido y el borde donde está.
    func size(_ edge: Edge4?) -> NSSize {
        let p = CGFloat(pending.count), w = CGFloat(working.count), both = p > 0 && w > 0
        if expanded {
            let list = p * 98 + w * 62 + (p > 0 ? 26 : 0) + (w > 0 ? 26 : 0)
            return NSSize(width: 340, height: min(max(150, 56 + list), min(560, area.height - 40)))
        }
        let long: CGFloat = both ? 124 : 94
        return edge.vertical ? NSSize(width: 34, height: long) : NSSize(width: long, height: 34)
    }

    func dismiss(_ i: Item) {
        dismissed[i.id] = i.since
        dismissed = dismissed.filter { Date().timeIntervalSince1970 - $0.value < 8 * 86400 }
        UserDefaults.standard.set(dismissed, forKey: "dismissed")
        refresh()
    }

    func open(_ i: Item) {
        if let h = i.hostSessionId, h.range(of: "^local_[A-Za-z0-9-]+$", options: .regularExpression) != nil,
           let u = URL(string: "claude://claude.ai/epitaxy/\(h)") {
            NSWorkspace.shared.open(u)
        } else if let b = i.bundleId, let app = NSRunningApplication.runningApplications(withBundleIdentifier: b).first {
            app.activate()
        }
        // Lo terminado queda visto (se quita o no, según la opción); una pregunta sigue pendiente hasta que respondas.
        if i.state == .done || i.state == .error {
            if keepOpened { hush(i.id, i.since, Date().timeIntervalSince1970) } else { dismiss(i) }
        }
        collapseAt = nil
        expanded = false
    }
}
