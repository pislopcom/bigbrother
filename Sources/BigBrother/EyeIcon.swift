import AppKit

/// The Big Brother eye: an eye crossed vertically by an exclamation mark.
enum EyeIcon {
    enum State: String, CaseIterable { case idle, inUse, blocked }

    /// Monochrome icons are templates, which macOS tints to suit the menu bar.
    static func image(_ state: State, inColor: Bool = false) -> NSImage {
        let color = inColor ? self.color(state) : .black
        let image = NSImage(size: NSSize(width: 24, height: 18), flipped: false) { _ in draw(state, color); return true }
        image.isTemplate = !inColor
        image.accessibilityDescription = switch state {
        case .idle: "Camera idle"
        case .inUse: "Camera in use"
        case .blocked: "Camera blocked"
        }
        return image
    }

    /// Red is bad (camera running), green is good (blocked), orange is in between.
    /// Mid-tones, so they stay readable on both light and dark menu bars.
    static func color(_ state: State) -> NSColor {
        switch state {
        case .idle: NSColor(srgbRed: 0.88, green: 0.45, blue: 0.04, alpha: 1)
        case .inUse: NSColor(srgbRed: 0.91, green: 0.20, blue: 0.18, alpha: 1)
        case .blocked: NSColor(srgbRed: 0.13, green: 0.62, blue: 0.29, alpha: 1)
        }
    }

    private static func draw(_ state: State, _ color: NSColor) {
        guard let context = NSGraphicsContext.current else { return }
        color.set()
        let left = NSPoint(x: 1.5, y: 9), right = NSPoint(x: 22.5, y: 9)

        if state == .blocked {
            // Closed lid with lashes
            let lid = NSBezierPath()
            lid.move(to: NSPoint(x: 1.5, y: 10.5))
            lid.curve(to: NSPoint(x: 22.5, y: 10.5), controlPoint1: NSPoint(x: 7, y: 4.5), controlPoint2: NSPoint(x: 17, y: 4.5))
            for (a, b) in [((4.6, 7.9), (2.9, 5.4)), ((8.0, 6.4), (7.0, 3.5)), ((16.0, 6.4), (17.0, 3.5)), ((19.4, 7.9), (21.1, 5.4))] {
                lid.move(to: NSPoint(x: a.0, y: a.1)); lid.line(to: NSPoint(x: b.0, y: b.1))
            }
            lid.lineWidth = 1.7; lid.lineCapStyle = .round
            lid.stroke()
        } else {
            let eye = NSBezierPath()
            eye.move(to: left)
            eye.curve(to: right, controlPoint1: NSPoint(x: 7, y: 17), controlPoint2: NSPoint(x: 17, y: 17))
            eye.curve(to: left, controlPoint1: NSPoint(x: 17, y: 1), controlPoint2: NSPoint(x: 7, y: 1))
            eye.close()
            eye.lineWidth = 1.6; eye.lineJoinStyle = .round
            eye.stroke()
            if state == .inUse { eye.fill() }
        }

        // Exclamation mark, with a clear gap around it so it reads against the eye
        let bar = NSBezierPath()
        bar.move(to: NSPoint(x: 10.3, y: 16.6))
        bar.curve(to: NSPoint(x: 13.7, y: 16.6), controlPoint1: NSPoint(x: 10.3, y: 18.2), controlPoint2: NSPoint(x: 13.7, y: 18.2))
        bar.line(to: NSPoint(x: 12.9, y: 6.6)); bar.line(to: NSPoint(x: 11.1, y: 6.6)); bar.close()
        let dot = NSBezierPath(ovalIn: NSRect(x: 10.3, y: 0.6, width: 3.4, height: 3.4))
        for shape in [bar, dot] { shape.lineJoinStyle = .round }

        context.compositingOperation = .clear
        for shape in [bar, dot] { shape.lineWidth = 2.8; shape.stroke(); shape.fill() }
        context.compositingOperation = .sourceOver
        color.set()
        for shape in [bar, dot] { shape.fill() }
    }

    /// Writes the Finder icon as an .iconset folder, which `iconutil` turns into an .icns file.
    static func renderAppIcon(to folder: String) throws {
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let side = CGFloat(points * scale)
                let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(side), pixelsHigh: Int(side), bitsPerSample: 8,
                                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
                // Apple's icon grid: an 824-point tile on a 1024-point canvas
                let tile = NSRect(x: 0, y: 0, width: side, height: side).insetBy(dx: side * 100 / 1024, dy: side * 100 / 1024)
                let shape = NSBezierPath(roundedRect: tile, xRadius: tile.width * 0.225, yRadius: tile.width * 0.225)
                NSGradient(starting: NSColor(srgbRed: 0.86, green: 0.16, blue: 0.14, alpha: 1),
                           ending: NSColor(srgbRed: 0.55, green: 0.05, blue: 0.07, alpha: 1))!.draw(in: shape, angle: -90)
                let width = tile.width * 0.8
                let eye = NSImage(size: NSSize(width: width, height: width * 0.75), flipped: false) { r in
                    EyeIcon.image(.idle).draw(in: r)
                    NSColor.white.set(); r.fill(using: .sourceIn)
                    return true
                }
                eye.draw(in: NSRect(x: tile.midX - width / 2, y: tile.midY - width * 0.375, width: width, height: width * 0.75))
                NSGraphicsContext.restoreGraphicsState()
                let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
                try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name))
            }
        }
    }

    /// Writes a sheet of all states, monochrome then color, on light and dark backgrounds, for checking the drawing.
    static func renderSheet(to path: String) throws {
        let scale: CGFloat = 8
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(177 * scale), pixelsHigh: Int(52 * scale), bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = NSSize(width: 177, height: 52)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        for (row, dark) in [false, true].enumerated() {
            (dark ? NSColor(white: 0.12, alpha: 1) : NSColor(white: 0.9, alpha: 1)).set()
            NSRect(x: 0, y: CGFloat(row) * 26, width: 177, height: 26).fill()
            for (column, state) in State.allCases.enumerated() {
                let tinted = NSImage(size: NSSize(width: 24 * scale, height: 18 * scale), flipped: false) { r in
                    EyeIcon.image(state).draw(in: r)
                    (dark ? NSColor.white : NSColor.black).set(); r.fill(using: .sourceIn)
                    return true
                }
                tinted.draw(in: NSRect(x: 4 + CGFloat(column) * 29, y: CGFloat(row) * 26 + 4, width: 24, height: 18))
                let colored = NSImage(size: tinted.size, flipped: false) { r in
                    EyeIcon.image(state, inColor: true).draw(in: r)
                    return true
                }
                colored.draw(in: NSRect(x: 91 + CGFloat(column) * 29, y: CGFloat(row) * 26 + 4, width: 24, height: 18))
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    }
}
