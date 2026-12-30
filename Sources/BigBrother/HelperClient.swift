import BigBrotherCore
import Foundation

enum HelperClient {
    static let installedPath = "/Library/PrivilegedHelperTools/\(HelperPaths.label)"
    static var bundledPath: String { Bundle.main.bundlePath + "/Contents/MacOS/bigbrother-helper" }

    static var isInstalled: Bool { FileManager.default.fileExists(atPath: installedPath) }
    static var isOutdated: Bool {
        isInstalled && !FileManager.default.contentsEqual(atPath: installedPath, andPath: bundledPath)
    }

    enum Reply: String {
        case blocked, unblocked, unsaved = "blocked unsaved"
        var isBlocked: Bool { self != .unblocked }
    }

    static func send(_ command: HelperCommand) -> Reply? {
        let reply = request("detail " + command.rawValue)
        // Only retry if an older helper explicitly refused the command.
        if reply == "error unknown command" { return request(command.rawValue).flatMap(Reply.init(rawValue:)) }
        return reply.flatMap(Reply.init(rawValue:))
    }

    private static func request(_ command: String) -> String? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        setTimeouts(fd, seconds: 3)
        var address = unixAddress(HelperPaths.socket)
        guard withSockaddr(&address, { connect(fd, $0, $1) }) == 0 else { return nil }
        // Only trust a reply that comes from root.
        var uid: uid_t = 1, gid: gid_t = 1
        guard getpeereid(fd, &uid, &gid) == 0, uid == 0 else { return nil }
        guard command.withCString({ write(fd, $0, strlen($0)) }) > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: 64)
        let n = read(fd, &buffer, buffer.count)
        guard n > 0 else { return nil }
        return String(decoding: buffer.prefix(n), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    enum AdminResult { case done, cancelled, failed(String) }

    static func install() -> AdminResult { runAsAdmin("install-helper.sh", [bundledPath, String(getuid())], "Big Brother needs your password to install the helper that blocks the camera.") }
    static func uninstall() -> AdminResult { runAsAdmin("uninstall-helper.sh", [], "Big Brother needs your password to remove its camera helper.") }

    /// Runs a bundled script through the standard macOS password dialog.
    private static func runAsAdmin(_ script: String, _ arguments: [String], _ prompt: String) -> AdminResult {
        let path = Bundle.main.bundlePath + "/Contents/Resources/" + script
        // Values are passed as arguments and quoted by AppleScript, never pasted into the script text.
        let source = """
        on run argv
            set c to "/bin/bash"
            repeat with a in (items 2 thru -1 of argv)
                set c to c & " " & quoted form of (a as text)
            end repeat
            do shell script c with prompt (item 1 of argv) with administrator privileges
        end run
        """
        let (status, output) = Shell.run("/usr/bin/osascript", ["-e", source, prompt, path] + arguments)
        if status == 0 { return .done }
        return output.contains("-128") ? .cancelled : .failed(output)
    }
}

enum Shell {
    static func run(_ path: String, _ arguments: [String]) -> (status: Int32, output: String) {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = pipe
        do { try process.run() } catch { return (-1, error.localizedDescription) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
