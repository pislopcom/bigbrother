// Root daemon that blocks the camera by keeping macOS's camera services from running.
// Accepts block / unblock / status on a Unix socket, from one user only.
// Usage: bigbrother-helper --uid <uid>
import BigBrotherCore
import Foundation

let cameraServices: Set<String> = [
    "/usr/sbin/appleh13camerad",
    "/usr/sbin/appleh16camerad",
    "/usr/libexec/cameracaptured",
    "/usr/libexec/ContinuityCaptureAgent",
    "/usr/libexec/com.apple.cmio.videodriverkithostextension.systemextension/Contents/MacOS/com.apple.cmio.videodriverkithostextension",
    "/System/Library/Frameworks/CoreMediaIO.framework/Versions/A/Resources/UVCAssistant.systemextension/Contents/MacOS/UVCAssistant",
    "/System/Library/Frameworks/CoreMediaIO.framework/Versions/A/Resources/VDC.plugin/Contents/Resources/VDCAssistant",
    "/System/Library/Frameworks/CoreMediaIO.framework/Resources/VDC.plugin/Contents/Resources/VDCAssistant",
]

func log(_ s: String) { FileHandle.standardError.write(Data((s + "\n").utf8)) }

guard getuid() == 0 else { log("must run as root"); exit(1) }
guard CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--uid",
      let allowedUID = uid_t(CommandLine.arguments[2]), allowedUID != 0 else { log("usage: --uid <uid>"); exit(1) }

/// Finds camera services. Only looks up paths for processes that are new, so it is cheap to call often.
final class Scanner {
    private var ignored: Set<pid_t> = []
    private var firstSeen: [pid_t: Date] = [:]

    func services() -> [pid_t] {
        var pids = [pid_t](repeating: 0, count: 8192)
        let n = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        guard n > 0 else { return [] }
        let live = Set(pids.prefix(n))
        ignored.formIntersection(live)
        firstSeen = firstSeen.filter { live.contains($0.key) }
        let now = Date()
        var found: [pid_t] = []
        for pid in live where !ignored.contains(pid) {
            var buf = [CChar](repeating: 0, count: 4096)
            let length = proc_pidpath(pid, &buf, UInt32(buf.count))
            if length > 0, cameraServices.contains(String(cString: buf)) { found.append(pid); continue }
            // launchd starts services through a stub that becomes the real program a moment later,
            // so keep re-checking a new process for a while before ignoring it.
            let seen = firstSeen[pid] ?? now
            firstSeen[pid] = seen
            if now.timeIntervalSince(seen) > 5 { ignored.insert(pid) }
        }
        return found
    }
}

/// All state below is only touched on this queue.
let queue = DispatchQueue(label: "state")
let scanner = Scanner()
var blocked = FileManager.default.fileExists(atPath: HelperPaths.state)

var unsaved = false

func signalServices(_ sig: Int32) { for pid in scanner.services() { kill(pid, sig) } }

func persist(_ on: Bool) -> Bool {
    let fm = FileManager.default
    if !on {
        if fm.fileExists(atPath: HelperPaths.state) { try? fm.removeItem(atPath: HelperPaths.state) }
        return !fm.fileExists(atPath: HelperPaths.state)
    }
    try? fm.createDirectory(atPath: (HelperPaths.state as NSString).deletingLastPathComponent,
                            withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
    return fm.createFile(atPath: HelperPaths.state, contents: Data())
}

// While blocked, the camera services are killed as soon as launchd restarts them, long before they could
// open a camera. Apps are then told there is no camera. Suspending the services instead also stops video,
// but freezes every app that asks for a camera until it is unblocked.
// Unblocking kills once more, so a request made while blocked can't go live by itself afterwards.
func handle(_ command: HelperCommand, detailed: Bool) -> String {
    switch command {
    case .block:
        if !blocked { blocked = true; signalServices(SIGKILL) }
        unsaved = !persist(true)
        if unsaved { log("could not save blocked state") }
    case .unblock:
        guard persist(false) else { return "error could not clear saved state" }
        unsaved = false
        if blocked { blocked = false; signalServices(SIGKILL) }
    case .status: break
    }
    if detailed && unsaved { return "blocked unsaved" }
    return blocked ? "blocked" : "unblocked"
}

let timer = DispatchSource.makeTimerSource(queue: queue)
timer.schedule(deadline: .now(), repeating: .milliseconds(100), leeway: .milliseconds(10))
timer.setEventHandler { if blocked { signalServices(SIGKILL) } }
timer.resume()

var signalSources: [DispatchSourceSignal] = []
for s in [SIGTERM, SIGINT] {
    signal(s, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: s, queue: queue)
    source.setEventHandler {
        unlink(HelperPaths.socket)
        exit(0)
    }
    source.resume()
    signalSources.append(source)
}

unlink(HelperPaths.socket)
let server = socket(AF_UNIX, SOCK_STREAM, 0)
var address = unixAddress(HelperPaths.socket)
umask(0o177)
guard server >= 0, withSockaddr(&address, { bind(server, $0, $1) }) == 0,
      chown(HelperPaths.socket, allowedUID, 0) == 0, listen(server, 8) == 0 else {
    log("socket setup failed: \(String(cString: strerror(errno)))"); exit(1)
}
umask(0o022)

Thread.detachNewThread {
    while true {
        let client = accept(server, nil, nil)
        if client < 0 { usleep(100_000); continue }
        defer { close(client) }
        setTimeouts(client, seconds: 2)
        var uid: uid_t = 0, gid: gid_t = 0
        guard getpeereid(client, &uid, &gid) == 0, uid == allowedUID else { continue }
        var buf = [UInt8](repeating: 0, count: 32)
        let n = read(client, &buf, buf.count)
        guard n > 0 else { continue }
        let text = String(decoding: buf.prefix(n), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        // Older apps only understand the original one-word replies.
        let detailed = text.hasPrefix("detail ")
        let command = HelperCommand(rawValue: detailed ? String(text.dropFirst(7)) : text)
        let reply = command.map { c in queue.sync { handle(c, detailed: detailed) } } ?? "error unknown command"
        _ = (reply + "\n").withCString { write(client, $0, strlen($0)) }
    }
}
dispatchMain()
