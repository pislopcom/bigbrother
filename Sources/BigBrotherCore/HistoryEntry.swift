import Foundation

/// One line of the history: a camera session or a note.
public struct HistoryEntry: Equatable, Identifiable {
    public enum What: Equatable {
        case used(end: Date?, endUnknown: Bool)
        case note(Note.Kind)
    }
    public enum Filter: CaseIterable { case all, use, requests, blocking }

    public let id: UUID
    public let date: Date
    public let app: String?
    public let what: What

    public func matches(_ filter: Filter) -> Bool {
        switch (filter, what) {
        case (.all, _), (.use, .used): true
        case (.requests, .note(let k)): [.asked, .allowed, .denied, .revoked].contains(k)
        case (.blocking, .note(let k)): [.cutOff, .blocked, .unblocked].contains(k)
        default: false
        }
    }
}

extension History {
    /// Everything recorded, newest first.
    public var entries: [HistoryEntry] {
        let used = sessions.map { HistoryEntry(id: $0.id, date: $0.start, app: $0.app, what: .used(end: $0.end, endUnknown: $0.endUnknown)) }
        let noted = notes.map { HistoryEntry(id: $0.id, date: $0.date, app: $0.app, what: .note($0.kind)) }
        return (used + noted).sorted { $0.date > $1.date }
    }
}

extension Array where Element == HistoryEntry {
    /// Groups entries by day and keeps their order.
    public func byDay(_ calendar: Calendar = .current) -> [(day: Date, entries: [HistoryEntry])] {
        var days: [(day: Date, entries: [HistoryEntry])] = []
        for e in self {
            let day = calendar.startOfDay(for: e.date)
            if days.last?.day == day { days[days.count - 1].entries.append(e) } else { days.append((day, [e])) }
        }
        return days
    }
}
