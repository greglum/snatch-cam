import AppKit
import SnatchCore

/// What was picked on the screen.
enum PickedPart: Equatable {
    case window(String)                       // its source id
    case area(CGDirectDisplayID, ScreenArea)
}

/// Dims the screens to choose what to record, as macOS's own screenshot tool does: click a window, or drag over an area.
@MainActor
final class ScreenPicker {
    private final class Panel: NSPanel { override var canBecomeKey: Bool { true } }   // for Esc

    private var panels: [NSPanel] = []
    private var done: ((PickedPart?) -> Void)?
    private var resigned: NSObjectProtocol?
    private var seeThrough: [NSWindow] = []
    var picking: Bool { !panels.isEmpty }

    /// `only`: an area of this display, no windows (`current`: the one it has). `done` gets nil when it was cancelled
    /// (Esc, or another app).
    func pick(only: CGDirectDisplayID? = nil, current: ScreenArea? = nil, done: @escaping (PickedPart?) -> Void) {
        cancel()
        let screens = NSScreen.screens.compactMap { s in DisplayOutline.id(of: s).map { (screen: s, id: $0) } }.filter { only == nil || $0.id == only }
        guard !screens.isEmpty, let main = NSScreen.screens.first else { return done(nil) }
        // Our own windows are in the way of what they are about to record.
        seeThrough = NSApp.windows.filter { w in w.isVisible && w.canBecomeMain && w.alphaValue == 1 && screens.contains { $0.screen == w.screen } }
        seeThrough.forEach { $0.alphaValue = 0 }
        let windows = only == nil ? SourceCatalog.windowsOnScreen().filter { $0.pid != getpid() } : []
        for (screen, id) in screens {
            let p = Panel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isReleasedWhenClosed = false
            p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false
            p.hidesOnDeactivate = false
            p.animationBehavior = .none
            p.level = .screenSaver
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            // From the top left of this display, as the view is.
            let origin = NSPoint(x: screen.frame.minX, y: main.frame.maxY - screen.frame.maxY)
            let v = ScreenPickerView(frame: NSRect(origin: .zero, size: screen.frame.size), display: id, pixelsPerPoint: SourceCatalog.pixelsPerPoint(id), current: current,
                                     windows: windows.map { ($0.source, $0.bounds.offsetBy(dx: -origin.x, dy: -origin.y)) }, windowsToo: only == nil)
            v.picked = { [weak self] in self?.finish($0) }
            p.contentView = v
            p.setFrame(screen.frame, display: true)
            p.orderFrontRegardless()
            p.makeFirstResponder(v)
            panels.append(p)
        }
        self.done = done
        (panels.first { $0.frame.contains(NSEvent.mouseLocation) } ?? panels[0]).makeKey()
        resigned = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { [weak self] _ in
            // Only from one screen's panel to the next one's? Known once the new one has become key.
            Task { @MainActor in
                guard let self, self.picking, !self.panels.contains(where: \.isKeyWindow) else { return }
                self.cancel()
            }
        }
    }

    func cancel() { if picking { finish(nil) } }

    private func finish(_ part: PickedPart?) {
        guard picking else { return }
        let old = panels
        panels = []
        if let r = resigned { NotificationCenter.default.removeObserver(r) }
        resigned = nil
        old.forEach { $0.orderOut(nil) }
        seeThrough.forEach { $0.alphaValue = 1 }
        seeThrough = []
        let d = done; done = nil
        d?(part)
    }
}

final class ScreenPickerView: NSView {
    private let display: CGDirectDisplayID
    private let k: Double
    private let current: ScreenArea?
    /// Front to back, in this view's coordinates.
    private let windows: [(source: SourceInfo, frame: NSRect)]
    private let windowsToo: Bool
    private var from: NSPoint?
    private(set) var selection: NSRect?
    private var pointer: NSPoint?
    var picked: (PickedPart?) -> Void = { _ in }
    /// A press that moves less than this is a click.
    private static let slop = 4.0

    init(frame: NSRect, display: CGDirectDisplayID, pixelsPerPoint: Double, current: ScreenArea? = nil, windows: [(source: SourceInfo, frame: NSRect)] = [], windowsToo: Bool = true) {
        self.display = display; k = pixelsPerPoint; self.current = current; self.windows = windows; self.windowsToo = windowsToo
        super.init(frame: frame)
        setAccessibilityLabel((windowsToo ? "Click a window to record it, or drag" : "Drag") + " over the part of the screen to record. Escape cancels.")
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }   // from the top left, as areas are
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    private func point(_ e: NSEvent) -> NSPoint { convert(e.locationInWindow, from: nil) }
    override func mouseMoved(with e: NSEvent) { pointer = point(e); needsDisplay = true }
    override func mouseExited(with e: NSEvent) { pointer = nil; needsDisplay = true }
    override func mouseDown(with e: NSEvent) { from = point(e); pointer = from; selection = nil; needsDisplay = true }

    override func mouseDragged(with e: NSEvent) {
        guard let from else { return }
        let p = point(e)
        guard selection != nil || hypot(p.x - from.x, p.y - from.y) >= Self.slop else { return }
        selection = Self.rect(from: from, to: p, wide: e.modifierFlags.contains(.shift), in: bounds)
        needsDisplay = true
    }

    override func mouseUp(with e: NSEvent) {
        let dragged = selection != nil
        from = nil; pointer = point(e)
        if dragged, let a = area { return picked(.area(display, a)) }
        if !dragged, let w = hovered { return picked(.window(w.source.id)) }
        selection = nil; needsDisplay = true
    }

    override func keyDown(with e: NSEvent) { if e.keyCode == 53 { picked(nil) } else { super.keyDown(with: e) } }
    override func cancelOperation(_ sender: Any?) { picked(nil) }

    /// The front window under the pointer.
    var hovered: (source: SourceInfo, frame: NSRect)? { pointer.flatMap { p in windows.first { $0.frame.contains(p) } } }

    /// The rectangle between two points, inside `bounds`; `wide`: 16:9, as large as fits between them.
    static func rect(from a: NSPoint, to b: NSPoint, wide: Bool, in bounds: NSRect) -> NSRect {
        let b = NSPoint(x: min(max(b.x, bounds.minX), bounds.maxX), y: min(max(b.y, bounds.minY), bounds.maxY))
        var w = abs(b.x - a.x), h = abs(b.y - a.y)
        if wide { (w, h) = (min(w, h * 16 / 9), min(h, w * 9 / 16)) }
        return NSRect(x: b.x < a.x ? a.x - w : a.x, y: b.y < a.y ? a.y - h : a.y, width: w, height: h)
    }

    /// The selection in pixels; nil while it is too small to record.
    var area: ScreenArea? {
        guard let s = selection else { return nil }
        let a = ScreenArea(x: Int((s.minX * k).rounded()), y: Int((s.minY * k).rounded()), width: Int((s.width * k).rounded()), height: Int((s.height * k).rounded()))
        guard a.width >= ScreenArea.smallest, a.height >= ScreenArea.smallest else { return nil }
        return a.fitted(to: (Int((bounds.width * k).rounded()), Int((bounds.height * k).rounded())))
    }

    override func draw(_ dirty: NSRect) {
        let target = selection ?? hovered?.frame
        let shade = NSBezierPath(rect: bounds)
        if let t = target { shade.append(NSBezierPath(rect: t)); shade.windingRule = .evenOdd }
        NSColor.black.withAlphaComponent(0.45).setFill()
        shade.fill()
        if let t = target {
            // Never quite clear: clicks go through a part of a window that has no colour at all.
            NSColor.systemRed.withAlphaComponent(selection == nil ? 0.18 : 0.01).setFill(); t.intersection(bounds).fill()
            NSColor.systemRed.setStroke()
            let line = NSBezierPath(rect: t.insetBy(dx: -1, dy: -1)); line.lineWidth = 2; line.stroke()
        }
        if let s = selection {
            label(area.map { "\($0.width) × \($0.height)" } ?? "Too small", 13, at: NSPoint(x: s.midX, y: s.maxY + 22 < bounds.maxY - 12 ? s.maxY + 22 : s.maxY - 22))
        } else if let w = hovered {
            let seen = w.frame.intersection(bounds), name = w.source.name
            label(name.count > 60 ? name.prefix(59) + "…" : name, 15, at: NSPoint(x: seen.midX, y: seen.midY - 14))
            label("Click to record this window  ·  drag for an area", 12, at: NSPoint(x: seen.midX, y: seen.midY + 18))
        } else {
            if let c = current {
                NSColor.white.withAlphaComponent(0.8).setStroke()
                let line = NSBezierPath(rect: NSRect(x: Double(c.x) / k, y: Double(c.y) / k, width: Double(c.width) / k, height: Double(c.height) / k))
                line.lineWidth = 2; line.setLineDash([6, 4], count: 2, phase: 0); line.stroke()
            }
            label(windowsToo ? "Click a window, or drag over an area" : "Drag over the part to record", 20, at: NSPoint(x: bounds.midX, y: bounds.midY - 14))
            label("Hold ⇧ for 16:9  ·  Esc to cancel", 13, at: NSPoint(x: bounds.midX, y: bounds.midY + 22))
        }
    }

    private func label(_ text: some StringProtocol, _ size: CGFloat, at c: NSPoint) {
        let s = String(text) as NSString, attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: NSColor.white]
        let z = s.size(withAttributes: attributes), half = z.width / 2 + 12
        let x = half * 2 < bounds.width ? min(max(c.x, half), bounds.maxX - half) : bounds.midX
        let box = NSRect(x: x - z.width / 2, y: c.y - z.height / 2, width: z.width, height: z.height)
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: box.insetBy(dx: -9, dy: -5), xRadius: 7, yRadius: 7).fill()
        s.draw(at: box.origin, withAttributes: attributes)
    }
}
