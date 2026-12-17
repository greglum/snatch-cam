import AppKit
@testable import SnatchCore
import Testing
@testable import SnatchCam

// What the window works out for itself. Nothing here opens a window, a device or the user's library.

@Test @MainActor func tilesFillTheSpaceTheyAreGiven() {
    #expect(Previews.layout(count: 0, in: CGSize(width: 800, height: 600)).width == 0)
    let one = Previews.layout(count: 1, in: CGSize(width: 1600, height: 900))
    #expect(one.cols == 1 && one.width == 1600)
    #expect(Previews.layout(count: 2, in: CGSize(width: 1600, height: 450)).cols == 2)
    #expect(Previews.layout(count: 2, in: CGSize(width: 600, height: 900)).cols == 1)
    #expect(Previews.layout(count: 4, in: CGSize(width: 1600, height: 900)).cols == 2)
    for n in 1...9 {   // and never spill out of it
        let (cols, w) = Previews.layout(count: n, in: CGSize(width: 1000, height: 700)), rows = (n + cols - 1) / cols
        #expect(w * CGFloat(cols) + 8 * CGFloat(cols - 1) <= 1000.01 && w * 9 / 16 * CGFloat(rows) + 8 * CGFloat(rows - 1) <= 700.01)
    }
}

@Test @MainActor func sourceLabelsAreShort() {
    func source(_ kind: SourceKind, _ name: String, _ detail: String = "") -> SourceInfo {
        SourceInfo(kind: kind, id: name, name: name, detail: detail, fingerprint: DeviceFingerprint(exactID: name, vendorModel: nil, name: name))
    }
    #expect(SourceRow.shortName(source(.microphone, "MacBook Pro Microphone")) == "MacBook Pro Mic")
    #expect(SourceRow.shortName(source(.camera, "Live Streamer CAP 4K")) == "CAP 4K")
    #expect(SourceRow.shortName(source(.systemAudio, "System Audio")) == "System")
    #expect(PreviewTile.longEdge("up to 1080×1920 · AVerMedia") == 1920)
    #expect(PreviewTile.longEdge("no numbers") == 0)
}

/// The sidebar said "5K·60" for a 5K display at 60 Hz that was being recorded at 2560 and 30 fps.
@Test @MainActor func theSidebarSaysWhatIsRecorded() {
    func output(_ kind: SourceKind, _ detail: String, _ change: (inout SceneOutput) -> Void = { _ in }) -> RecordedAs? {
        let s = SourceInfo(kind: kind, id: "x", name: "X", detail: detail, fingerprint: DeviceFingerprint(exactID: "x", vendorModel: nil, name: "X"))
        var o = SceneOutput(source: s, name: "X"); o.bitrate = 60_000_000; o.tenBit = true; change(&o)
        return RecordedAs(o, source: s)
    }
    let display = output(.display, "5120×2880 @ 60 Hz · main") { $0.maxLongEdge = 2560 }
    #expect(display?.size == "2560×1440" && display?.rate == "30 fps" && display?.stats == "2560×1440 · 30 · HEVC")
    #expect(display?.full == "2560×1440 at 30 fps, HEVC at 60 Mb/s, 10-bit")
    #expect(output(.display, "2560×1440 @ 60 Hz") { $0.codec = .h264 }?.full == "2560×1440 at 30 fps, H.264 at 60 Mb/s, 8-bit")  // H.264 is High profile
    #expect(output(.display, "5120×2880 @ 60 Hz") { $0.maxLongEdge = nil; $0.fps = 60 }?.stats == "5120×2880 · 60 · HEVC")
    #expect(output(.display, "1920×1080 @ 60 Hz")?.size == "1920×1080")                   // never scaled up
    #expect(output(.display, "5120×2880 @ 60 Hz") { $0.size = [1280, 720] }?.size == "1280×720")
    #expect(output(.window, "2552×3224")?.stats == "2552×3224 · 30 · HEVC")
    let camera = output(.camera, "up to 3840×2160 · AVerMedia") { $0.codec = .proresLT }
    #expect(camera?.full == "3840×2160, ProRes LT" && camera?.rate == nil)
    #expect(output(.display, "") == nil && output(.microphone, "Apple 48000 2") == nil)
}

/// The average colour of a small area, in points from the top left.
@MainActor private func colour(_ image: NSImage, _ x: Int, _ y: Int) -> NSColor? {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 512, pixelsHigh: 512, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                               isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: 512, height: 512))
    return rep.colorAt(x: x, y: y)
}

@Test @MainActor func theRecordingIconHasARedDotInItsCorner() throws {
    let plain = NSImage(size: NSSize(width: 512, height: 512), flipped: false) { NSColor.blue.setFill(); $0.fill(); return true }
    let badged = RecordingIcon.badged(plain)
    let dot = try #require(colour(badged, 395, 395))
    #expect(dot.redComponent > 0.8 && dot.blueComponent < 0.5)
    let rest = try #require(colour(badged, 100, 100))
    #expect(rest.blueComponent > 0.8 && rest.redComponent < 0.2)
}

/// One picker for both: a click takes the window under the pointer, a drag an area in pixels from the top left.
@Test @MainActor func clickPicksAWindowAndDragAnArea() throws {
    func win(_ id: String) -> SourceInfo {
        SourceInfo(kind: .window, id: id, name: "App — \(id)", detail: "800×600", fingerprint: DeviceFingerprint(exactID: id, vendorModel: nil, name: id))
    }
    func view(windowsToo: Bool = true) -> ScreenPickerView {
        ScreenPickerView(frame: NSRect(x: 0, y: 0, width: 1000, height: 600), display: 7, pixelsPerPoint: 2,
                         windows: windowsToo ? [(win("front"), NSRect(x: 300, y: 100, width: 200, height: 200)), (win("back"), NSRect(x: 100, y: 50, width: 600, height: 400))] : [],
                         windowsToo: windowsToo)
    }
    let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 600), styleMask: [.borderless], backing: .buffered, defer: true)
    w.isReleasedWhenClosed = false
    var v = view(), got: [PickedPart?] = []
    func use(_ new: ScreenPickerView) { v = new; w.contentView = v; v.picked = { got.append($0) } }
    use(v)
    /// From the top left, in points.
    func mouse(_ t: NSEvent.EventType, _ x: Double, _ y: Double, _ flags: NSEvent.ModifierFlags = []) throws {
        let e = try #require(NSEvent.mouseEvent(with: t, location: NSPoint(x: x, y: 600 - y), modifierFlags: flags, timestamp: 0, windowNumber: w.windowNumber,
                                                context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        switch t { case .leftMouseDown: v.mouseDown(with: e); case .leftMouseDragged: v.mouseDragged(with: e); case .mouseMoved: v.mouseMoved(with: e); default: v.mouseUp(with: e) }
    }
    func drag(_ a: (Double, Double), _ b: (Double, Double), _ flags: NSEvent.ModifierFlags = []) throws -> PickedPart?? {
        got = []
        try mouse(.leftMouseDown, a.0, a.1); try mouse(.leftMouseDragged, b.0, b.1, flags); try mouse(.leftMouseUp, b.0, b.1, flags)
        return got.first
    }
    let area = { (x: Int, y: Int, w: Int, h: Int) in PickedPart.area(7, ScreenArea(x: x, y: y, width: w, height: h)) }
    #expect(try drag((100, 50), (500, 350)) == area(200, 100, 800, 600))   // also over windows
    #expect(try drag((500, 350), (100, 50)) == area(200, 100, 800, 600))
    #expect(try drag((100, 50), (1400, 900)) == area(200, 100, 1800, 1100))   // off the display
    #expect(try drag((100, 100), (420, 500), .shift) == area(200, 200, 640, 360))
    #expect(try drag((100, 100), (130, 130)) == nil)   // too small for an area, too far for a click
    #expect(try drag((350, 150), (351, 152)) == .window("front"))   // a click is never quite still
    #expect(try drag((150, 400), (150, 400)) == .window("back"))
    #expect(try drag((900, 550), (900, 550)) == nil)   // no window there: still picking
    try mouse(.mouseMoved, 350, 150)
    #expect(v.hovered?.source.id == "front")
    if let dir = ProcessInfo.processInfo.environment["SNATCH_SHOTS"] {   // to look at
        for (name, x) in [("window", 350.0), ("nothing", 900)] {
            try mouse(.mouseMoved, x, x == 900 ? 550 : 150)
            let rep = try #require(v.bitmapImageRepForCachingDisplay(in: v.bounds)); v.cacheDisplay(in: v.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/picker-\(name).png"))
        }
        try mouse(.leftMouseDown, 200, 150); try mouse(.leftMouseDragged, 700, 420)
        let rep = try #require(v.bitmapImageRepForCachingDisplay(in: v.bounds)); v.cacheDisplay(in: v.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/picker-area.png"))
    }
    got = []; v.cancelOperation(nil)
    #expect(got == [nil])
    use(view(windowsToo: false))   // changing an area: windows don't count
    #expect(try drag((350, 150), (350, 150)) == nil)
}

@Test @MainActor func windowsAreListedByApp() {
    func w(_ id: String, _ name: String) -> SourceInfo {
        SourceInfo(kind: .window, id: id, name: name, detail: "800×600", fingerprint: DeviceFingerprint(exactID: id, vendorModel: nil, name: name))
    }
    let apps = AddPart.apps([w("1", "Safari — A — B"), w("2", "Mail"), w("3", "Safari — C")])
    #expect(apps.map(\.name) == ["Mail", "Safari"] && apps[1].windows.map(\.id) == ["1", "3"])
    #expect(AddPart.title(w("1", "Safari — A — B")) == "A — B" && AddPart.title(w("2", "Mail")) == nil)
}

@Test func onlyACopyThatCantBeUpdatedOffersToMove() {
    #expect(MoveToApplications.offer(readOnly: false, build: "230", installed: nil) == nil)
    #expect(MoveToApplications.offer(readOnly: true, build: "230", installed: nil) == .move)
    #expect(MoveToApplications.offer(readOnly: true, build: "230", installed: ("0.3.1", "99")) == .replace(version: "0.3.1"))
    #expect(MoveToApplications.offer(readOnly: true, build: "230", installed: ("0.3.12", "230")) == .open)
    #expect(MoveToApplications.offer(readOnly: true, build: "230", installed: ("0.4.0", "300")) == .open)
}

@Test func anAppIsInstalledWholeOrNotAtAll() throws {
    let fm = FileManager.default, dir = fm.temporaryDirectory.appendingPathComponent("move-\(UUID())")
    defer { try? fm.removeItem(at: dir) }
    let app = dir.appendingPathComponent("image/Snatch Cam.app"), apps = dir.appendingPathComponent("Applications"), there = apps.appendingPathComponent("Snatch Cam.app")
    try fm.createDirectory(at: app, withIntermediateDirectories: true); try fm.createDirectory(at: apps, withIntermediateDirectories: true)
    let file = app.appendingPathComponent("x")
    try Data("new".utf8).write(to: file)
    #expect(setxattr(file.path, "com.apple.quarantine", "q", 1, 0, 0) == 0)
    for _ in 0..<2 {   // into an empty place, then over the one that is there
        try MoveToApplications.install(app, at: there)
        #expect(try String(contentsOf: there.appendingPathComponent("x"), encoding: .utf8) == "new")
        #expect(getxattr(there.appendingPathComponent("x").path, "com.apple.quarantine", nil, 0, 0, 0) == -1)
        #expect(try fm.contentsOfDirectory(atPath: apps.path) == ["Snatch Cam.app"])
        try Data("old".utf8).write(to: there.appendingPathComponent("x"))
    }
    #expect(throws: (any Error).self) { try MoveToApplications.install(dir.appendingPathComponent("gone.app"), at: there) }
    #expect(try String(contentsOf: there.appendingPathComponent("x"), encoding: .utf8) == "old")
    #expect(try fm.contentsOfDirectory(atPath: apps.path) == ["Snatch Cam.app"])
}
