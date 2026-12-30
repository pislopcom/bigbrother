import BigBrotherCore
import SwiftUI

/// One history line, used in the panel and in the history window.
struct HistoryRow: View {
    let entry: HistoryEntry

    var body: some View {
        HStack(spacing: 8) {
            Text(Format.time(entry.date)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                .frame(width: 58, alignment: .leading)
            if let app = entry.app {
                Image(nsImage: AppInfo.icon(app)).resizable().frame(width: 16, height: 16)
                Text(AppInfo.name(app)).font(.callout).lineLimit(1).truncationMode(.middle)
            } else {
                Image(nsImage: EyeIcon.image(.blocked)).resizable().frame(width: 16, height: 12)
            }
            Text(Format.what(entry.what)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 0)
            Text(trailing).font(.caption.monospacedDigit())
        }
    }

    private var trailing: String {
        guard case .used(let end, let unknown) = entry.what else { return "" }
        if unknown { return "end unknown" }
        return end.map { Format.duration($0.timeIntervalSince(entry.date)) } ?? "now"
    }
}

/// The whole history, with search and a filter.
struct HistoryView: View {
    @ObservedObject var model: AppModel
    @StateObject private var ui = Choices()

    /// An object because `@State` is a macro in the current SDK, and the Command Line Tools lack its plugin.
    private final class Choices: ObservableObject {
        @Published var search = ""
        @Published var filter = HistoryEntry.Filter.all
        @Published var confirmingClear = false
    }

    var body: some View {
        let all = model.history.entries
        let shown = all.filter { $0.matches(ui.filter) && matchesSearch($0) }
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("Show", selection: $ui.filter) {
                    ForEach(HistoryEntry.Filter.allCases, id: \.self) { Text(Format.filter($0)).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                TextField("Search apps and events", text: $ui.search).textFieldStyle(.roundedBorder)
            }
            .padding(12)
            Divider()
            if shown.isEmpty {
                Text(all.isEmpty ? "Nothing recorded yet." : "Nothing matches.")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(shown.byDay(), id: \.day) { day in
                        Section(Format.day(day.day)) { ForEach(day.entries) { HistoryRow(entry: $0) } }
                    }
                }
            }
            Divider()
            HStack {
                Text(shown.count == all.count ? "\(all.count) entries" : "\(shown.count) of \(all.count) entries")
                Text("Kept for 90 days")
                Spacer()
                Button("Clear History…") { ui.confirmingClear = true }.disabled(all.isEmpty)
            }
            .font(.caption).foregroundStyle(.secondary)
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
        .frame(minWidth: 520, minHeight: 320)
        .confirmationDialog("Clear the whole history?", isPresented: $ui.confirmingClear) {
            Button("Clear History", role: .destructive) { model.clearHistory() }
        } message: {
            Text("This can't be undone. Your Allow and Disallow choices are kept.")
        }
    }

    private func matchesSearch(_ e: HistoryEntry) -> Bool {
        let text = ui.search.trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return true }
        return [e.app.map(AppInfo.name), e.app, Format.what(e.what)].contains { $0?.localizedStandardContains(text) ?? false }
    }
}

/// Opens the history window. Big Brother is in the Dock only while the window is open.
final class HistoryWindow: NSObject, NSWindowDelegate {
    private let model: AppModel
    private var window: NSWindow?

    init(model: AppModel) { self.model = model }

    static func make(_ model: AppModel) -> NSWindow {
        let w = NSWindow(contentViewController: NSHostingController(rootView: HistoryView(model: model)))
        w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        w.title = "Camera History"
        w.setContentSize(NSSize(width: 640, height: 560))
        w.isReleasedWhenClosed = false
        w.center()
        return w
    }

    func show() {
        if window == nil {
            let w = Self.make(model)
            w.setFrameAutosaveName("History")
            w.delegate = self
            window = w
        }
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ n: Notification) {
        window = nil
        NSApp.setActivationPolicy(.accessory)
    }

    /// Without a menu, Command-W, Command-Q and copy and paste in the search field do nothing.
    static func menu() -> NSMenu {
        let bar = NSMenu()
        func add(_ title: String, _ items: [(String, Selector, String)]) {
            let m = NSMenu(title: title), i = NSMenuItem()
            for (name, action, key) in items { m.addItem(NSMenuItem(title: name, action: action, keyEquivalent: key)) }
            i.submenu = m
            bar.addItem(i)
        }
        add("Big Brother", [("Hide Big Brother", #selector(NSApplication.hide(_:)), "h"),
                            ("Quit Big Brother", #selector(NSApplication.terminate(_:)), "q")])
        add("Edit", [("Undo", Selector(("undo:")), "z"), ("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
                     ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")])
        add("Window", [("Close", #selector(NSWindow.performClose(_:)), "w"), ("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")])
        return bar
    }
}
