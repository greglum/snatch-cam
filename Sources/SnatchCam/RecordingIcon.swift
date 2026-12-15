import AppKit

/// The app's icon in the Dock and the app switcher: plain when idle, with a red record badge while a take is recording.
@MainActor
enum RecordingIcon {
    private static let plain = NSImage(named: NSImage.applicationIconName)

    static func show(recording: Bool) {
        // nil puts the bundle's own icon back.
        NSApp?.applicationIconImage = recording ? plain.map(badged) : nil
    }

    /// `icon` with a record dot in its lower right corner, big enough to see at Dock size.
    static func badged(_ icon: NSImage) -> NSImage {
        NSImage(size: NSSize(width: 512, height: 512), flipped: false) { r in
            icon.draw(in: r)
            let d = r.width * 0.42
            let badge = NSRect(x: r.maxX - d - r.width * 0.02, y: r.minY + r.height * 0.02, width: d, height: d)
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = .black.withAlphaComponent(0.5); shadow.shadowBlurRadius = 14; shadow.shadowOffset = NSSize(width: 0, height: -5)
            shadow.set()
            NSColor.white.setFill()
            NSBezierPath(ovalIn: badge).fill()
            NSGraphicsContext.restoreGraphicsState()
            NSColor.systemRed.setFill()
            NSBezierPath(ovalIn: badge.insetBy(dx: d * 0.11, dy: d * 0.11)).fill()
            return true
        }
    }
}
