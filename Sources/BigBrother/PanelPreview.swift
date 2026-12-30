import AppKit
import ScreenCaptureKit
import SwiftUI

/// Opens the real panel, or the history window, above a colorful backdrop for a moment and captures it. Liquid Glass can't be drawn
/// offscreen, and an app may capture its own windows without screen recording permission.
@available(macOS 26.0, *)
enum PanelPreview {
    @MainActor static func capture(to path: String, history: Bool) async throws {
        let screen = NSScreen.main!.visibleFrame
        let frame = NSRect(x: screen.midX - (history ? 360 : 260), y: screen.midY - 340, width: history ? 720 : 520, height: 680)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.level = .floating
        let backdrop = NSHostingView(rootView: LinearGradient(colors: [.teal, .indigo, .pink], startPoint: .topLeading, endPoint: .bottomTrailing))
        window.contentView = backdrop
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        let popover = NSPopover()
        if history {
            let w = HistoryWindow.make(AppModel())
            w.level = .floating
            w.setFrameOrigin(NSPoint(x: frame.midX - w.frame.width / 2, y: frame.midY - w.frame.height / 2))
            w.makeKeyAndOrderFront(nil)
        } else {
            popover.contentViewController = NSHostingController(rootView: PanelView(model: AppModel()))
            popover.show(relativeTo: NSRect(x: 250, y: 20, width: 20, height: 20), of: backdrop, preferredEdge: .maxY)
            popover.contentViewController?.view.window?.makeKey()
        }
        try await Task.sleep(for: .seconds(1.5))

        let content = try await SCShareableContent.currentProcess
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? content.displays.first else {
            throw CocoaError(.featureUnsupported)
        }
        let filter = SCContentFilter(display: display, including: content.windows)
        let configuration = SCStreamConfiguration()
        let top = NSScreen.screens[0].frame.height
        configuration.sourceRect = CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height)
        configuration.width = Int(frame.width) * 2
        configuration.height = Int(frame.height) * 2
        configuration.scalesToFit = true
        configuration.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    }
}
