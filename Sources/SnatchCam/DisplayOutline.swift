import AppKit

/// A red outline around one display, while its row in the sidebar is under the pointer: which monitor is this?
///
/// Never shown during a take: screen capture records every window, this one included.
@MainActor
final class DisplayOutline {
    private var panel: NSPanel?
    private(set) var displayID: CGDirectDisplayID?

    static let width: CGFloat = 10

    func show(_ id: CGDirectDisplayID) {
        guard id != displayID else { return }
        hide()
        // No screen of its own: gone since the list was read, or mirroring another display.
        guard let screen = NSScreen.screens.first(where: { Self.id(of: $0) == id }) else { return }
        let p = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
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
        let v = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        v.wantsLayer = true
        v.layer?.borderColor = NSColor.systemRed.cgColor
        v.layer?.borderWidth = Self.width
        p.contentView = v
        p.setFrame(screen.frame, display: true)
        p.orderFrontRegardless()
        panel = p; displayID = id
    }

    /// Hides it; with an id, only if it is that display's. (Moving between rows, the new row's "enter" can come
    /// before the old row's "exit".)
    func hide(_ id: CGDirectDisplayID? = nil) {
        guard id == nil || id == displayID else { return }
        panel?.orderOut(nil)
        panel = nil; displayID = nil
    }

    private static func id(of screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}
