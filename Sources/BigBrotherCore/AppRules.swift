/// The user's own allow/disallow choices, kept separately from macOS's permissions.
public struct AppRules: Codable, Equatable {
    public private(set) var disallowed: Set<String> = []
    public init() {}

    public func isDisallowed(_ app: String) -> Bool { disallowed.contains(app) }

    public mutating func set(_ app: String, disallowed no: Bool) {
        if no { disallowed.insert(app) } else { disallowed.remove(app) }
    }
}
