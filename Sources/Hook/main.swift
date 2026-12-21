// Receptor de los hooks de Claude Code. Lee el evento por stdin y guarda el estado.
// No imprime nada y siempre termina con 0: nunca debe influir en Claude.
import CryptoKit
import Foundation

func hash(_ value: Any?) -> String? {
    guard let value, JSONSerialization.isValidJSONObject(value),
          let d = try? JSONSerialization.data(withJSONObject: value, options: .sortedKeys) else { return nil }
    return SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined()
}

/// Primera línea con texto, sin marcas de Markdown y corta.
func summarize(_ text: String?) -> String {
    let line = (text ?? "").split(separator: "\n")
        .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "#*-_`>| \t")) }
        .first { !$0.isEmpty } ?? ""
    let clean = line.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
    return clean.count > 220 ? String(clean.prefix(219)) + "…" : clean
}

func handle(_ e: [String: Any], _ env: [String: String]) throws {
    guard let id = e["session_id"] as? String,
          id.range(of: "^[A-Za-z0-9_-]{1,100}$", options: .regularExpression) != nil,
          let event = e["hook_event_name"] as? String else { return }
    let entry = env["CLAUDE_CODE_ENTRYPOINT"] ?? "cli"
    if entry.hasPrefix("sdk") { return }   // ejecuciones automáticas, sin persona mirando

    let fm = FileManager.default
    try fm.createDirectory(at: Paths.sessions, withIntermediateDirectories: true,
                           attributes: [.posixPermissions: 0o700])
    let lock = open(Paths.home.appendingPathComponent(".lock").path, O_CREAT | O_RDWR, 0o600)
    if lock >= 0 { flock(lock, LOCK_EX) }
    defer { if lock >= 0 { close(lock) } }

    let old = RecordFile.load(id)
    let tool = e["tool_name"] as? String
    let input = e["tool_input"] as? [String: Any]
    let inSubagent = e["agent_id"] is String

    func put(_ s: SessionState, _ message: String, tool: String? = nil, hash h: String? = nil) throws {
        try RecordFile.save(Record(
            sessionId: id, state: s, cwd: e["cwd"] as? String ?? old?.cwd ?? "", message: message,
            updatedAt: Date().timeIntervalSince1970, entrypoint: entry,
            bundleId: env["__CFBundleIdentifier"] ?? old?.bundleId,
            hostSessionId: env["CLAUDE_CODE_HOST_SESSION_ID"] ?? old?.hostSessionId,
            pendingTool: tool, pendingHash: h))
    }
    func question() throws {
        let q = (input?["questions"] as? [[String: Any]])?.first?["question"] as? String
        try put(.question, tool == "ExitPlanMode" ? "Hay un plan para aprobar" : summarize(q), tool: tool)
    }

    switch event {
    case "UserPromptSubmit":
        try put(.working, "")
    case "PreToolUse":
        if tool == "AskUserQuestion" || tool == "ExitPlanMode" { try question() }
    case "PermissionRequest":
        if tool == "AskUserQuestion" || tool == "ExitPlanMode" { try question(); return }
        // Solo la descripción: el comando puede traer secretos.
        let detail = summarize(input?["description"] as? String)
        try put(.permission, "Pide usar \(tool ?? "una herramienta")" + (detail.isEmpty ? "" : ": \(detail)"),
                tool: tool, hash: hash(input))
    case "PostToolUse", "PostToolUseFailure":
        // Otra herramienta en paralelo no resuelve el permiso pendiente.
        guard let old, old.state.needsAnswer, old.pendingTool == tool else { return }
        if old.state == .permission, old.pendingHash != hash(input) { return }
        try put(.working, "")
    case "Stop":
        if inSubagent { return }
        let tasks = e["background_tasks"] as? [[String: Any]] ?? []
        // Con agentes en marcha, Claude continúa solo: todavía no terminó.
        let busy = tasks.contains {
            let t = ($0["type"] as? String ?? "").lowercased()
            return $0["status"] as? String == "running" && (t.contains("agent") || t.contains("workflow"))
        }
        try busy ? put(.working, "") : put(.done, summarize(e["last_assistant_message"] as? String))
    case "StopFailure":
        if inSubagent { return }
        try put(.error, "Se detuvo por un error: \(e["error"] as? String ?? "desconocido")")
    case "SessionEnd":
        // La app de escritorio cierra procesos inactivos; lo terminado sigue pendiente de revisar.
        let reason = e["reason"] as? String ?? "other"
        if entry == "claude-desktop", reason == "other", old?.state == .done || old?.state == .error { return }
        try? fm.removeItem(at: RecordFile.url(id))
    default: break
    }
}

let data = FileHandle.standardInput.readDataToEndOfFile()
if let e = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
    try? handle(e, ProcessInfo.processInfo.environment)
}
exit(0)
