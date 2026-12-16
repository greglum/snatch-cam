import AppKit
import SnatchCore

/// A red outline around a display, an area or a window, while its row in the sidebar is under the pointer: which is this?
///
/// Never shown during a take: screen capture records every window, this one included.
@MainActor
final class DisplayOutline {
    private var panel: NSPanel?
    /// What is outlined, by the name its row gave it.
    private(set) var shown: String?

    static let width: CGFloat = 10

    /// A display, or an area of it. Nothing if the display has no screen of its own: gone since the list was read, or
    /// mirroring another.
    func show(_ key: String, display id: CGDirectDisplayID, area: ScreenArea? = nil) {
        guard let f = Self.screen(id)?.frame else { return hide() }
        guard let area else { return show(key, frame: f) }
        let k = SourceCatalog.pixelsPerPoint(id)
        show(key, around: NSRect(x: f.minX + Double(area.x) / k, y: f.maxY - Double(area.y + area.height) / k, width: Double(area.width) / k, height: Double(area.height) / k))
    }

    func show(_ key: String, window id: CGWindowID) {
        guard let b = SourceCatalog.windowBounds(id), let main = NSScreen.screens.first else { return hide() }
        show(key, around: NSRect(x: b.minX, y: main.frame.maxY - b.maxY, width: b.width, height: b.height))
    }

    private func show(_ key: String, around r: NSRect) { show(key, frame: r.insetBy(dx: -Self.width, dy: -Self.width)) }

    private func show(_ key: String, frame: NSRect) {
        guard key != shown else { return }
        hide()
        let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isReleasedWhenClosed = false
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false
        p.hidesOnDeactivate = false
        p.animationBehavior = .none   // gone at once when hidden, not faded: a take may be about to start
        // It is only a picture: clicks go to what is under it, and VoiceOver and window lists skip it.
        p.ignoresMouseEvents = true
        p.setAccessibilityElement(false)
        // Over the menu bar, the Dock and full-screen apps, on whichever Space that display shows.
        p.level = .screenSaver
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let v = NSView(frame: NSRect(origin: .zero, size: frame.size))
        v.wantsLayer = true
        v.layer?.borderColor = NSColor.systemRed.cgColor
        v.layer?.borderWidth = Self.width
        p.contentView = v
        p.setFrame(frame, display: true)
        p.orderFrontRegardless()
        panel = p; shown = key
    }

    /// Hides it; with a key, only if it is that row's. (Moving between rows, the new row's "enter" can come
    /// before the old row's "exit".)
    func hide(_ key: String? = nil) {
        guard key == nil || key == shown else { return }
        panel?.orderOut(nil)
        panel = nil; shown = nil
    }

    static func screen(_ id: CGDirectDisplayID) -> NSScreen? { NSScreen.screens.first { Self.id(of: $0) == id } }

    static func id(of screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}
