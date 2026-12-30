import Foundation

public struct Session: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var app: String
    public var start: Date
    public var end: Date?
    /// The end was never logged (for example the Mac shut down), so `end` is a guess.
    public var endUnknown = false
}

public struct Note: Codable, Equatable, Identifiable {
    public enum Kind: String, Codable { case asked, allowed, denied, revoked, cutOff, blocked, unblocked }
    public var id = UUID()
    public var date: Date
    public var app: String?
    public var kind: Kind

    public init(date: Date, app: String?, kind: Kind) { self.date = date; self.app = app; self.kind = kind }
}

public struct History: Codable, Equatable {
    public var sessions: [Session] = []
    public var notes: [Note] = []
    /// Last permission macOS reported: true = allowed, false = denied, absent = unknown.
    public var permissions: [String: Bool] = [:]
    public var rules = AppRules()
    /// Newest log event already recorded, so a replay adds nothing twice.
    public var lastEvent: Date?

    public static let unknownApp = "unknown"
    public init() {}

    public var activeApps: Set<String> { Set(sessions.filter { $0.end == nil }.map(\.app)) }

    /// Every app we know anything about, most recent first.
    public var knownApps: [String] {
        var latest: [String: Date] = [:]
        for s in sessions { latest[s.app] = max(latest[s.app] ?? .distantPast, s.end ?? .distantFuture) }
        for n in notes { if let a = n.app { latest[a] = max(latest[a] ?? .distantPast, n.date) } }
        for a in Array(permissions.keys) + Array(rules.disallowed) where latest[a] == nil { latest[a] = .distantPast }
        latest[Self.unknownApp] = nil
        return latest.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
    }

    public mutating func apply(_ event: CameraEvent, at date: Date) {
        switch event {
        case .active(let apps):
            for i in sessions.indices where sessions[i].end == nil && !apps.contains(sessions[i].app) {
                sessions[i].end = date
            }
            for app in apps.subtracting(activeApps).sorted() { sessions.append(Session(app: app, start: date)) }
        case .prompted(let app):
            notes.append(Note(date: date, app: app, kind: .asked))
        case .answered(let app, let allowed):
            permissions[app] = allowed
            notes.append(Note(date: date, app: app, kind: allowed ? .allowed : .denied))
        case .permission(let app, let allowed):
            permissions[app] = allowed
        case .revoked(let app):
            permissions[app] = nil
            notes.append(Note(date: date, app: app, kind: .revoked))
        }
        lastEvent = max(lastEvent ?? date, date)
    }

    /// Closes sessions left open by a shutdown. The log never recorded when they ended.
    public mutating func closeSessions(startedBefore boot: Date) {
        for i in sessions.indices where sessions[i].end == nil && sessions[i].start < boot {
            sessions[i].end = max(sessions[i].start, min(lastEvent ?? sessions[i].start, boot))
            sessions[i].endUnknown = true
        }
    }

    public mutating func prune(olderThan cutoff: Date) {
        sessions.removeAll { ($0.end ?? .distantFuture) < cutoff }
        notes.removeAll { $0.date < cutoff }
    }

    /// Clears the record but keeps rules, permissions and sessions still running.
    public mutating func clear() {
        sessions.removeAll { $0.end != nil }
        notes.removeAll()
    }
}

public struct HistoryStore {
    public let url: URL
    public init(url: URL) { self.url = url }

    public func load() throws -> History {
        guard FileManager.default.fileExists(atPath: url.path) else { return History() }
        return try JSONDecoder().decode(History.self, from: Data(contentsOf: url))
    }

    public func save(_ history: History) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(history).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
