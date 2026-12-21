import Foundation

/// Estado de una sesión de Claude, tal como lo dejan los hooks en disco.
enum SessionState: String, Codable {
    case working, done, question, permission, error
    var needsUser: Bool { self != .working }
    /// Se resuelve respondiendo, no solo mirando la sesión.
    var needsAnswer: Bool { self == .question || self == .permission }
}

struct Record: Codable, Equatable {
    var sessionId: String
    var state: SessionState
    var cwd: String
    var message: String
    var updatedAt: Double          // segundos desde 1970
    var entrypoint: String         // claude-desktop, cli, claude-vscode...
    var bundleId: String?          // app que contiene la sesión
    var hostSessionId: String?     // local_..., solo en la app de escritorio
    var pendingTool: String?
    var pendingHash: String?
    var project: String { (cwd as NSString).lastPathComponent }
}

enum Paths {
    static var home: URL {
        if let p = ProcessInfo.processInfo.environment["SESSION_DOCK_HOME"] { return URL(fileURLWithPath: p) }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/SessionDock")
    }
    static var sessions: URL { home.appendingPathComponent("sessions") }
}

enum RecordFile {
    static func url(_ id: String) -> URL { Paths.sessions.appendingPathComponent(id + ".json") }
    static func load(_ id: String) -> Record? {
        guard let d = try? Data(contentsOf: url(id)) else { return nil }
        return try? JSONDecoder().decode(Record.self, from: d)
    }
    static func save(_ r: Record) throws {
        let u = url(r.sessionId)
        try JSONEncoder().encode(r).write(to: u, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: u.path)
    }
}
