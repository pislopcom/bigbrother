import AppKit
import BigBrotherCore
import ServiceManagement
import UserNotifications

final class AppModel: ObservableObject {
    @Published private(set) var history = History()
    @Published private(set) var health = LogWatcher.Health.starting
    @Published private(set) var blocked = false
    @Published private(set) var blockUnsaved = false
    @Published private(set) var helperInstalled = HelperClient.isInstalled
    @Published private(set) var helperOutdated = HelperClient.isOutdated
    @Published private(set) var helperSilent = false
    @Published private(set) var streaming = false
    @Published private(set) var busy = false
    @Published private(set) var startsAtLogin = SMAppService.mainApp.status == .enabled
    @Published private(set) var asking: Set<String> = []
    @Published var message: String?
    @Published var colorIcon = UserDefaults.standard.bool(forKey: "colorIcon") {
        didSet { UserDefaults.standard.set(colorIcon, forKey: "colorIcon") }
    }

    var inUse: Bool { streaming || !history.activeApps.isEmpty }
    var iconState: EyeIcon.State { inUse ? .inUse : blocked ? .blocked : .idle }

    private let store: HistoryStore
    private let hardware = CameraHardware()
    private lazy var watcher = LogWatcher(since: { [weak self] in self?.history.lastEvent })
    private let work = DispatchQueue(label: "helper")
    private var caughtUp = false
    private var streamingSince: Date?
    private var ticks = 0
    private var saveScheduled = false
    private var cutting: Set<String> = []

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        store = HistoryStore(url: support.appendingPathComponent("BigBrother/history.json"))
        do { history = try store.load() } catch {
            // Keep the unreadable file instead of overwriting it.
            let aside = store.url.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: store.url, to: aside)
            message = "The saved history couldn't be read. It was kept as \(aside.lastPathComponent), and your Disallow choices need setting again."
        }
    }

    func start() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        watcher.onHealth = { [weak self] in self?.health = $0 }
        watcher.onEvent = { [weak self] in self?.receive($0, at: $1, live: $2) }
        watcher.onCaughtUp = { [weak self] in
            guard let self else { return }
            self.caughtUp = true
            self.history.closeSessions(startedBefore: Self.bootTime)
            self.history.prune(olderThan: Date().addingTimeInterval(-90 * 86400))
            self.save()
            self.enforce()
        }
        watcher.start()
        refreshHelper()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
    }

    func stop() { watcher.stop(); writeNow() }

    // MARK: Events

    private func receive(_ event: CameraEvent, at date: Date, live: Bool) {
        history.apply(event, at: date)
        save()
        guard live else { return }
        switch event {
        case .active: enforce()
        case .prompted(let app):
            asking.insert(app)
            let name = AppInfo.name(app)
            notify("\(name) wants to use the camera", history.rules.isDisallowed(app)
                ? "You disallowed \(name) in Big Brother. It will be cut off even if you click Allow."
                : "Answer the macOS prompt, or open Big Brother to disallow it.")
        case .answered(let app, _): asking.remove(app)
        default: break
        }
    }

    private func tick() {
        ticks += 1
        if ticks % 5 == 0 { refreshHelper() }
        let now = hardware?.isStreaming ?? false
        if now != streaming { streaming = now }
        streamingSince = now ? streamingSince ?? Date() : nil
        guard caughtUp else { return }
        // The camera is on but the log named nobody.
        if let since = streamingSince, history.activeApps.isEmpty, Date().timeIntervalSince(since) > 5 {
            history.apply(.active([History.unknownApp]), at: Date()); save()
        } else if !now, history.activeApps == [History.unknownApp] {
            history.apply(.active([]), at: Date()); save()
        }
    }

    // MARK: Blocking

    private func showBlock(_ reply: HelperClient.Reply?) {
        let on = reply?.isBlocked ?? false
        if blocked != on { blocked = on }
        if blockUnsaved != (reply == .unsaved) { blockUnsaved = reply == .unsaved }
    }

    func setBlocked(_ on: Bool) {
        guard !busy else { return }
        if on, !helperInstalled { installHelper(thenBlock: true); return }
        busy = true
        work.async {
            let reply = HelperClient.send(on ? .block : .unblock)
            DispatchQueue.main.async {
                self.busy = false
                if let reply { self.showBlock(reply) }
                if reply?.isBlocked == on {
                    self.message = nil
                    self.note(nil, on ? .blocked : .unblocked)
                } else {
                    self.message = "The helper didn't \(on ? "block" : "unblock") the camera. Try reinstalling it from the menu below."
                }
            }
        }
    }

    func installHelper(thenBlock: Bool = false) {
        admin(HelperClient.install) {
            // launchd needs a moment to start it.
            self.work.async {
                for _ in 0..<20 where HelperClient.send(.status) == nil { usleep(250_000) }
                DispatchQueue.main.async { self.refreshHelper(); if thenBlock { self.setBlocked(true) } }
            }
        }
    }

    func uninstallHelper() { admin(HelperClient.uninstall) { self.blocked = false; self.refreshHelper() } }

    private func admin(_ action: @escaping () -> HelperClient.AdminResult, then: @escaping () -> Void) {
        guard !busy else { return }
        busy = true
        DispatchQueue.global().async {
            let result = action()
            DispatchQueue.main.async {
                self.busy = false
                switch result {
                case .done: self.message = nil; self.helperInstalled = HelperClient.isInstalled; then()
                case .cancelled: break
                case .failed(let why): self.message = "That didn't work: \(why)"
                }
            }
        }
    }

    func refreshHelper() {
        work.async {
            let installed = HelperClient.isInstalled, outdated = HelperClient.isOutdated
            let reply = installed ? HelperClient.send(.status) : nil
            DispatchQueue.main.async {
                if self.helperInstalled != installed { self.helperInstalled = installed }
                if self.helperOutdated != outdated { self.helperOutdated = outdated }
                if self.helperSilent != (installed && reply == nil) { self.helperSilent = installed && reply == nil }
                if !self.busy { self.showBlock(reply) }
            }
        }
    }

    // MARK: App rules

    func setDisallowed(_ app: String, _ no: Bool) {
        guard history.rules.isDisallowed(app) != no else { return }
        history.rules.set(app, disallowed: no)
        save()
        asking.remove(app)
        if no {
            if history.activeApps.contains(app) { enforce() } else { reset(app) }
        } else if history.permissions[app] == false {
            reset(app)
        }
    }

    private func reset(_ app: String) {
        DispatchQueue.global().async {
            guard let problem = Enforcer.resetPermission(app) else { return }
            DispatchQueue.main.async { self.message = "Couldn't reset \(AppInfo.name(app))'s macOS permission: \(problem)" }
        }
    }

    private func enforce() {
        guard caughtUp else { return }
        for app in history.activeApps where history.rules.isDisallowed(app) && !cutting.contains(app) { cutOff(app) }
    }

    /// Stops the app's camera access with the gentlest method that works, then revokes its permission.
    private func cutOff(_ app: String) {
        cutting.insert(app)
        note(app, .cutOff)
        notify("Cut off \(AppInfo.name(app))", "It used the camera after you disallowed it.")
        let alone = history.activeApps == [app]
        work.async {
            if !Enforcer.killVideoCaptureProcess(of: app) {
                // Restarting the camera services ends the stream without quitting the app,
                // but it would also interrupt any other app using the camera.
                if alone, HelperClient.send(.status) == .unblocked {
                    _ = HelperClient.send(.block)
                    _ = HelperClient.send(.unblock)
                } else {
                    DispatchQueue.main.async { Enforcer.quit(app) }
                }
            }
        }
        reset(app)
        after(3) {
            guard self.isStillUsing(app) else { self.cutting.remove(app); return }
            Enforcer.quit(app)
            self.after(3) {
                if self.isStillUsing(app) { Enforcer.forceQuit(app) }
                self.after(2) { self.cutting.remove(app); self.enforce() }
            }
        }
    }

    private func isStillUsing(_ app: String) -> Bool { history.activeApps.contains(app) && history.rules.isDisallowed(app) }
    private func after(_ s: Double, _ body: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: body) }

    // MARK: Other

    func setStartsAtLogin(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {
            message = "Couldn't change the login setting: \(error.localizedDescription)"
        }
        startsAtLogin = SMAppService.mainApp.status == .enabled
    }

    func clearHistory() { history.clear(); save() }

    private func note(_ app: String?, _ kind: Note.Kind) {
        history.notes.append(Note(date: Date(), app: app, kind: kind)); save()
    }

    private func notify(_ title: String, _ body: String) {
        let content = UNMutableNotificationContent()
        content.title = title; content.body = body
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    private func save() {
        guard !saveScheduled else { return }
        saveScheduled = true
        after(0.5) { self.saveScheduled = false; self.writeNow() }
    }

    private func writeNow() {
        do { try store.save(history) } catch { message = "Couldn't save the history: \(error.localizedDescription)" }
    }

    private static var bootTime: Date {
        var tv = timeval(), size = MemoryLayout<timeval>.size
        sysctlbyname("kern.boottime", &tv, &size, nil, 0)
        return Date(timeIntervalSince1970: Double(tv.tv_sec))
    }
}

/// Display names and icons for bundle ids, cached.
enum AppInfo {
    private static var cache: [String: (String, NSImage)] = [:]
    static func name(_ id: String) -> String { info(id).0 }
    static func icon(_ id: String) -> NSImage { info(id).1 }

    private static func info(_ id: String) -> (String, NSImage) {
        if let hit = cache[id] { return hit }
        let result: (String, NSImage)
        if id == History.unknownApp {
            result = ("Unknown app", NSImage(systemSymbolName: "questionmark.app", accessibilityDescription: nil)!)
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            let name = FileManager.default.displayName(atPath: url.path)
            result = (name.hasSuffix(".app") ? String(name.dropLast(4)) : name, NSWorkspace.shared.icon(forFile: url.path))
        } else {
            result = (id, NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil)!)
        }
        cache[id] = result
        return result
    }
}
