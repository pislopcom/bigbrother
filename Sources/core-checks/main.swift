// Checks for the log parser and history, using message formats captured from macOS 27.2.1.
import BigBrotherCore
import Foundation

var failures = 0
func check(_ ok: Bool, _ name: String) { print(ok ? "ok   " : "FAIL ", name); if !ok { failures += 1 } }
let t0 = Date(timeIntervalSince1970: 1_000_000)
func t(_ s: Double) -> Date { t0.addingTimeInterval(s) }
let act = "Active activity attributions changed to "
let p = LogParser()

check(p.parse(message: act + "[\"cam:com.brave.Browser\"]", pid: 1, date: t0) == .active(["com.brave.Browser"]), "camera start")
check(p.parse(message: act + "[]", pid: 1, date: t0) == .active([]), "camera stop")
check(p.parse(message: act + "[\"scr:com.apple.systemuiserver\", \"mic:a.b\"]", pid: 1, date: t0) == .active([]), "screen and mic only")
check(p.parse(message: act + "[\"cam:a.b\", \"mic:a.b\", \"cam:c.d\"]", pid: 1, date: t0) == .active(["a.b", "c.d"]), "two apps")

// Prompt and answer
let ctx = "AUTHREQ_CTX: msgID=9.2, function=<private>, service=kTCCServiceCamera, preflight=no, query=1, client_dict=(null), daemon_dict=<private>"
func result(_ id: String, _ v: Int) -> String { "AUTHREQ_RESULT: msgID=\(id), authValue=\(v), authReason=2, authVersion=1, desired_auth=0, error=(null)," }
check(p.parse(message: ctx, pid: 1, date: t0) == nil, "context alone")
_ = p.parse(message: "AUTHREQ_SUBJECT: msgID=9.2, subject=a.b,", pid: 1, date: t0)
check(p.parse(message: "AUTHREQ_PROMPTING: msgID=9.2, service=kTCCServiceCamera, subject=Sub:{a.b}Resp:{TCCDProcess: identifier=a.b, pid=9},", pid: 1, date: t0) == .prompted("a.b"), "prompt")
check(p.parse(message: result("9.2", 2), pid: 2, date: t0) == nil, "same id from the other tccd ignored")
check(p.parse(message: result("9.2", 2), pid: 1, date: t0) == .answered("a.b", allowed: true), "answer")
check(p.parse(message: result("9.2", 2), pid: 1, date: t0) == nil, "answer reported once")

// Existing decision
for (value, want) in [(0, CameraEvent.permission("a.b", allowed: false)), (2, .permission("a.b", allowed: true)), (1, nil)] as [(Int, CameraEvent?)] {
    _ = p.parse(message: ctx, pid: 1, date: t0)
    _ = p.parse(message: "AUTHREQ_SUBJECT: msgID=9.2, subject=a.b,", pid: 1, date: t0)
    check(p.parse(message: result("9.2", value), pid: 1, date: t0) == want, "lookup value \(value)")
}
_ = p.parse(message: "AUTHREQ_SUBJECT: msgID=7.1, subject=x.y,", pid: 1, date: t0)
check(p.parse(message: result("7.1", 2), pid: 1, date: t0) == nil, "other services ignored")
let pub = ", service=kTCCServiceCamera, identifier_type=Bundle ID, identifier=a.b> to 4 subscribers: {"
check(p.parse(message: "Publishing <TCCDEvent: type=Delete" + pub, pid: 1, date: t0) == .revoked("a.b"), "revoked")
check(p.parse(message: "Publishing <TCCDEvent: type=Create" + pub, pid: 1, date: t0) == nil, "create ignored")

// JSON line
let line = #"{"timestamp":"2026-12-15 10:29:31.991521+0000","processID":1,"eventMessage":"Active activity attributions changed to [\"cam:a.b\"]"}"#
let parsed = p.parse(line: Data(line.utf8))
check(parsed?.event == .active(["a.b"]) && abs(parsed!.date.timeIntervalSince1970 - 1797330571.991) < 0.01, "ndjson line")
check(p.parse(line: Data("Filtering the log data".utf8)) == nil, "non-JSON line")

// History
var h = History()
h.apply(.active(["a"]), at: t(0)); h.apply(.active(["a", "b"]), at: t(5)); h.apply(.active(["b"]), at: t(9))
check(h.sessions.count == 2 && h.sessions[0].end == t(9) && h.activeApps == ["b"], "overlapping sessions")
h.apply(.active(["b"]), at: t(10))
check(h.sessions.count == 2, "repeat event adds nothing")
h.closeSessions(startedBefore: t(100))
check(h.activeApps.isEmpty && h.sessions[1].endUnknown && h.sessions[1].end == t(10), "shutdown closes session")
h.apply(.answered("c", allowed: true), at: t(20)); check(h.permissions["c"] == true, "permission stored")
h.apply(.revoked("c"), at: t(21)); check(h.permissions["c"] == nil, "permission cleared")
h.rules.set("z", disallowed: true)
let entries = h.entries
check(entries.map(\.app) == ["c", "c", "b", "a"], "entries newest first")
check(entries.filter { $0.matches(.use) }.count == 2 && entries.filter { $0.matches(.requests) }.count == 2
    && entries.filter { $0.matches(.blocking) }.isEmpty && entries.filter { $0.matches(.all) }.count == 4, "entry filters")
var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
var two = History(); two.apply(.prompted("a"), at: t(0)); two.apply(.prompted("b"), at: t(1)); two.apply(.prompted("c"), at: t(86400))
check(two.entries.byDay(utc).map { $0.entries.map(\.app) } == [["c"], ["b", "a"]], "entries grouped by day")
check(h.knownApps == ["c", "b", "a", "z"], "apps sorted by recency")
let store = HistoryStore(url: FileManager.default.temporaryDirectory.appendingPathComponent("bb-check-\(getpid())/h.json"))
try store.save(h)
check(try store.load() == h, "save and load")
try FileManager.default.removeItem(at: store.url.deletingLastPathComponent())
h.prune(olderThan: t(9.5)); check(h.sessions.map(\.app) == ["b"], "prune")
h.apply(.active(["q"]), at: t(30)); h.clear()
check(h.sessions.map(\.app) == ["q"] && h.notes.isEmpty && h.rules.isDisallowed("z"), "clear keeps rules and running session")

print(failures == 0 ? "All checks passed" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
