import AppKit
import BigBrotherCore

/// Carries out "Disallow".
enum Enforcer {
    /// Forgets macOS's decision for this app, so it has to ask again. Returns an error message on failure.
    static func resetPermission(_ app: String) -> String? {
        let (status, output) = Shell.run("/usr/bin/tccutil", ["reset", "Camera", app])
        return status == 0 ? nil : output
    }

    /// Chromium browsers open the camera in a separate process, so ending that leaves the browser open.
    /// Returns false if there was no such process.
    static func killVideoCaptureProcess(of app: String) -> Bool {
        let roots = NSRunningApplication.runningApplications(withBundleIdentifier: app).compactMap { $0.bundleURL?.path }
        guard !roots.isEmpty else { return false }
        var pids = [pid_t](repeating: 0, count: 8192)
        let n = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        var killed = false
        for pid in pids.prefix(max(0, n)) where pid > 0 {
            var buffer = [CChar](repeating: 0, count: 4096)
            guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { continue }
            let path = String(cString: buffer)
            if roots.contains(where: { path.hasPrefix($0 + "/") }), arguments(of: pid).contains("video_capture.mojom.VideoCaptureService") {
                killed = kill(pid, SIGKILL) == 0 || killed
            }
        }
        return killed
    }

    static func quit(_ app: String) {
        for running in NSRunningApplication.runningApplications(withBundleIdentifier: app) { running.terminate() }
    }

    static func forceQuit(_ app: String) {
        for running in NSRunningApplication.runningApplications(withBundleIdentifier: app) { running.forceTerminate() }
    }

    private static func arguments(of pid: pid_t) -> String {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return "" }
        var data = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &data, &size, nil, 0) == 0 else { return "" }
        return String(decoding: data.prefix(size), as: UTF8.self)
    }
}
