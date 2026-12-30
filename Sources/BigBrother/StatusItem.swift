import AppKit
import Combine
import SwiftUI

@available(macOS 26.0, *)
final class StatusItem: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let model: AppModel
    private let historyWindow: HistoryWindow
    private var observer: AnyCancellable?

    init(model: AppModel) {
        self.model = model
        historyWindow = HistoryWindow(model: model)
        super.init()
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: PanelView(model: model) { [weak self] in
            self?.popover.performClose(nil)
            self?.historyWindow.show()
        })
        item.autosaveName = "BigBrother"
        item.button?.target = self
        item.button?.action = #selector(toggle)
        // objectWillChange fires before the value changes, so read it on the next pass.
        observer = model.objectWillChange.receive(on: RunLoop.main).sink { [weak self] in self?.update() }
        update()
    }

    private var shown: (EyeIcon.State, Bool)?
    private func update() {
        let wanted = (model.iconState, model.colorIcon)
        if let shown, shown == wanted { return }
        shown = wanted
        let image = EyeIcon.image(wanted.0, inColor: wanted.1)
        item.button?.image = image
        item.button?.toolTip = image.accessibilityDescription
    }

    @objc private func toggle() {
        guard let button = item.button else { return }
        if popover.isShown { popover.performClose(nil); return }
        model.refreshHelper()
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        // Without focus, macOS draws the glass buttons dimmed.
        popover.contentViewController?.view.window?.makeKey()
    }
}
