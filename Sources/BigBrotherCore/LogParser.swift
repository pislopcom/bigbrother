import Foundation

/// Something the system log told us about the camera.
public enum CameraEvent: Equatable {
    /// The full set of apps using the camera right now.
    case active(Set<String>)
    /// macOS showed its camera permission prompt for this app.
    case prompted(String)
    /// The user answered that prompt.
    case answered(String, allowed: Bool)
    /// tccd looked up an existing decision for this app.
    case permission(String, allowed: Bool)
    /// The stored decision was removed, so the app has to ask again.
    case revoked(String)
}

/// Turns `log --style ndjson` lines into camera events.
/// Stateful because tccd spreads one permission request over several messages.
public final class LogParser {
    public static let predicate = """
    (subsystem == "com.apple.controlcenter" AND category == "sensor-indicators" \
    AND eventMessage BEGINSWITH "Active activity attributions changed to") \
    OR (process == "tccd" AND subsystem == "com.apple.TCC" AND (\
    (eventMessage BEGINSWITH "AUTHREQ_CTX" AND eventMessage CONTAINS "kTCCServiceCamera") \
    OR (eventMessage BEGINSWITH "AUTHREQ_PROMPTING" AND eventMessage CONTAINS "kTCCServiceCamera") \
    OR eventMessage BEGINSWITH "AUTHREQ_SUBJECT" \
    OR eventMessage BEGINSWITH "AUTHREQ_RESULT" \
    OR (eventMessage BEGINSWITH "Publishing" AND eventMessage CONTAINS "kTCCServiceCamera")))
    """

    private struct Request { var subject: String?; var prompted = false; var date: Date }
    private var requests: [String: Request] = [:]
    private let formatter: DateFormatter

    public init() {
        formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSSSSZ"
    }

    public func parse(line: Data) -> (date: Date, event: CameraEvent)? {
        guard let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let message = json["eventMessage"] as? String,
              let stamp = json["timestamp"] as? String,
              let date = formatter.date(from: stamp) else { return nil }
        let pid = (json["processID"] as? Int) ?? 0
        return parse(message: message, pid: pid, date: date).map { (date, $0) }
    }

    public func parse(message m: String, pid: Int, date: Date) -> CameraEvent? {
        if m.hasPrefix("Active activity attributions changed to") {
            return .active(Self.cameraUsers(in: m))
        }
        if m.hasPrefix("Publishing") {
            guard m.contains("kTCCServiceCamera"), m.contains("type=Delete"),
                  let id = Self.between(m, "identifier=", [",", ">"]) else { return nil }
            return .revoked(id)
        }
        // Two tccd processes run (system and user), so message ids are only unique per process.
        guard let msg = Self.between(m, "msgID=", [","]) else { return nil }
        let key = "\(pid)/\(msg)"

        if m.hasPrefix("AUTHREQ_CTX"), m.contains("service=kTCCServiceCamera") {
            requests = requests.filter { date.timeIntervalSince($0.value.date) < 3600 }
            requests[key] = Request(date: date)
        } else if m.hasPrefix("AUTHREQ_SUBJECT") {
            requests[key]?.subject = Self.between(m, "subject=", [","])
        } else if m.hasPrefix("AUTHREQ_PROMPTING"), m.contains("service=kTCCServiceCamera") {
            guard let id = Self.between(m, "subject=Sub:{", ["}"]) else { return nil }
            requests[key] = Request(subject: id, prompted: true, date: date)
            return .prompted(id)
        } else if m.hasPrefix("AUTHREQ_RESULT"), let request = requests[key],
                  let value = Self.between(m, "authValue=", [","]) {
            requests[key] = nil
            // 0 = denied, 2 = allowed; anything else means there is no decision yet.
            guard let id = request.subject, value == "0" || value == "2" else { return nil }
            return request.prompted ? .answered(id, allowed: value == "2")
                                    : .permission(id, allowed: value == "2")
        }
        return nil
    }

    /// `["cam:com.brave.Browser", "mic:…"]` → `{com.brave.Browser}`
    static func cameraUsers(in message: String) -> Set<String> {
        Set(message.components(separatedBy: "\"").filter { $0.hasPrefix("cam:") }.map { String($0.dropFirst(4)) })
    }

    static func between(_ s: String, _ start: String, _ ends: Set<Character>) -> String? {
        guard let r = s.range(of: start) else { return nil }
        let value = s[r.upperBound...].prefix { !ends.contains($0) }
        return value.isEmpty ? nil : String(value)
    }
}
