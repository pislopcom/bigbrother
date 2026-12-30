import AppKit

/// The value after a command line flag, if the flag was given.
func option(_ flag: String) -> String? {
    guard let i = CommandLine.arguments.firstIndex(of: flag), i + 1 < CommandLine.arguments.count else { return nil }
    return CommandLine.arguments[i + 1]
}

@available(macOS 26.0, *)
final class Delegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    var statusItem: StatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = HistoryWindow.menu()
        statusItem = StatusItem(model: model)
        model.start()
    }

    func applicationWillTerminate(_ notification: Notification) { model.stop() }
}

/// Held until the app ends, also after a crash. False if another copy has it.
func isOnlyCopy() -> Bool {
    let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("BigBrother")
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let lock = open(folder.appendingPathComponent("running.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
    return lock < 0 || flock(lock, LOCK_EX | LOCK_NB) == 0 || errno != EWOULDBLOCK
}

@available(macOS 26.0, *)
@MainActor func run() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    if let path = option("--render-panel") ?? option("--render-history") {
        app.appearance = NSAppearance(named: CommandLine.arguments.contains("--dark") ? .darkAqua : .aqua)
        Task { @MainActor in
            do { try await PanelPreview.capture(to: path, history: option("--render-history") != nil); exit(0) } catch { print("capture failed: \(error)"); exit(1) }
        }
        app.run()
    }
    if !isOnlyCopy() { exit(0) }
    let delegate = Delegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}

if let path = option("--render-icons") { try EyeIcon.renderSheet(to: path); exit(0) }
if let folder = option("--render-app-icon") { try EyeIcon.renderAppIcon(to: folder); exit(0) }

// Liquid Glass needs macOS 26. Info.plist enforces that; only the helper would run on older versions.
if #available(macOS 26.0, *) {
    MainActor.assumeIsolated { run() }
} else {
    fatalError("Big Brother needs macOS 26 or later")
}
