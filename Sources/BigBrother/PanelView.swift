import BigBrotherCore
import SwiftUI

@available(macOS 26.0, *)
struct PanelView: View {
    @ObservedObject var model: AppModel
    var showHistory: () -> Void = {}

    var body: some View {
        // Liquid Glass for the controls, plain content between them. The popover supplies the glass behind it all.
        VStack(spacing: 0) {
            header.padding([.horizontal, .top], 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) { apps; history }
                    .padding(.horizontal, 20).padding(.vertical, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            // No fade mask here: masking turns off vibrancy, which makes secondary text unreadable on glass.
            .padding(.vertical, 4)
            footer.padding([.horizontal, .bottom], 10).padding(.top, 4)
        }
        .frame(width: 380, height: 560)
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(nsImage: EyeIcon.image(model.iconState, inColor: model.colorIcon)).resizable().frame(width: 40, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(status).font(.headline)
                    if let statusDetail { Text(statusDetail).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Block camera").font(.caption)
                    Toggle("Block camera", isOn: Binding(get: { model.blocked }, set: { model.setBlocked($0) }))
                        .toggleStyle(.switch).labelsHidden().disabled(model.busy)
                }
            }
            if model.blocked && model.streaming { banner("The camera is on even though it's blocked. Cover the lens.") }
            if model.health == .unavailable { banner("Monitoring unavailable: the macOS log can't be read. Retrying.") }
            if model.blockUnsaved { banner("The camera is blocked, but the block couldn't be saved and won't survive a restart.") }
            if model.helperSilent { banner("The blocking helper isn't responding. Reinstall it from the gear menu.") }
            if model.helperOutdated { banner("The blocking helper is out of date. Reinstall it from the gear menu.") }
            if let message = model.message { banner(message) }
        }
        .padding(14)
        .glassEffect(.regular.tint(tint), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    /// Only in color mode, and only when there is something to say.
    private var tint: Color? {
        guard model.colorIcon, model.iconState != .idle else { return nil }
        return Color(nsColor: EyeIcon.color(model.iconState)).opacity(0.25)
    }

    private var status: String {
        if model.inUse { return "Camera in use" }
        if model.blocked { return "Camera blocked" }
        return switch model.health {
        case .starting: "Reading history…"
        case .ok: "Camera idle"
        case .unavailable: "Camera state unknown"
        }
    }

    private var statusDetail: String? {
        let users = model.history.activeApps.map(AppInfo.name).sorted()
        if !users.isEmpty { return users.joined(separator: ", ") }
        if model.blocked { return "By software. To be sure, cover the lens." }
        return model.helperInstalled ? nil : "Blocking needs a one-time setup"
    }

    private func banner(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.caption).fixedSize(horizontal: false, vertical: true)
            .padding(8).frame(maxWidth: .infinity, alignment: .leading)
            .background(.orange.opacity(0.18), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: Apps

    private var apps: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Apps").font(.subheadline.bold())
            let known = model.history.knownApps
            if known.isEmpty { Text("No app has used or asked for the camera yet.").font(.caption).foregroundStyle(.secondary) }
            ForEach(known, id: \.self) { app in
                HStack(spacing: 8) {
                    Image(nsImage: AppInfo.icon(app)).resizable().frame(width: 26, height: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(AppInfo.name(app)).lineLimit(1).truncationMode(.middle)
                        Text(detail(app)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    Picker("Camera access for \(AppInfo.name(app))", selection: Binding(
                        get: { model.history.rules.isDisallowed(app) }, set: { model.setDisallowed(app, $0) })) {
                        Text("Allow").tag(false)
                        Text("Disallow").tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
                .padding(model.asking.contains(app) ? 6 : 0)
                .background(model.asking.contains(app) ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }

    private func detail(_ app: String) -> String {
        if model.asking.contains(app) { return "Asking for the camera now" }
        let last = model.history.sessions.last { $0.app == app }
        let used = last.map { $0.end == nil ? "Using it now" : "Used " + Format.relative($0.end!) } ?? "Never used"
        let permission = switch model.history.permissions[app] {
        case true?: "allowed"
        case false?: "denied"
        case nil: "unknown"
        }
        return "\(used)\nmacOS: \(permission)"
    }

    // MARK: History

    /// The panel shows only the latest entries. The history window has the rest.
    private static let recentCount = 8

    private var history: some View {
        let all = model.history.entries
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("History").font(.subheadline.bold())
                Spacer()
                if !all.isEmpty { Button("Show All (\(all.count))…", action: showHistory).buttonStyle(.link).font(.caption) }
            }
            if all.isEmpty { Text("Nothing recorded yet.").font(.caption).foregroundStyle(.secondary) }
            ForEach(Array(all.prefix(Self.recentCount)).byDay(), id: \.day) { day in
                Text(Format.day(day.day)).font(.caption).foregroundStyle(.secondary).padding(.top, 4)
                ForEach(day.entries) { HistoryRow(entry: $0) }
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        GlassEffectContainer {
            HStack {
                Button("Camera Settings…", systemImage: "web.camera") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
                }
                Spacer()
                Menu {
                    Picker("Menu Bar Icon", selection: $model.colorIcon) {
                        Text("Monochrome").tag(false)
                        Text("Color").tag(true)
                    }
                    Toggle("Start at Login", isOn: Binding(get: { model.startsAtLogin }, set: { model.setStartsAtLogin($0) }))
                    Divider()
                    Button(model.helperInstalled ? "Reinstall Blocking Helper…" : "Install Blocking Helper…") { model.installHelper() }
                    if model.helperInstalled { Button("Remove Blocking Helper…") { model.uninstallHelper() } }
                } label: { Image(systemName: "gearshape").accessibilityLabel("Options") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .frame(width: 30, height: 30)
                .glassEffect(.regular.interactive(), in: .circle)
                .disabled(model.busy)
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .buttonStyle(.glass)
        .controlSize(.large)
    }
}

enum Format {
    static func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }
    static func relative(_ d: Date) -> String { d.formatted(.relative(presentation: .named)) }
    static func day(_ d: Date) -> String {
        if Calendar.current.isDateInToday(d) { return "Today" }
        if Calendar.current.isDateInYesterday(d) { return "Yesterday" }
        return d.formatted(date: .complete, time: .omitted)
    }
    static func duration(_ s: TimeInterval) -> String {
        let s = max(1, Int(s.rounded()))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m \(s % 60)s" }
        return "\(s / 3600)h \(s % 3600 / 60)m"
    }
    static func filter(_ f: HistoryEntry.Filter) -> String {
        switch f {
        case .all: "All"
        case .use: "Camera use"
        case .requests: "Requests"
        case .blocking: "Blocking"
        }
    }
    static func what(_ w: HistoryEntry.What) -> String {
        switch w {
        case .used: "Used the camera"
        case .note(let kind): note(kind)
        }
    }
    static func note(_ k: Note.Kind) -> String {
        switch k {
        case .asked: "Asked for permission"
        case .allowed: "Allowed in macOS"
        case .denied: "Denied in macOS"
        case .revoked: "Permission reset"
        case .cutOff: "Cut off"
        case .blocked: "Camera blocked"
        case .unblocked: "Camera unblocked"
        }
    }
}
