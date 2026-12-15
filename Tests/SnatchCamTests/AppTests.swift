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
    #expect([5120, 3840, 2560, 1920, 1280].map(SourceRow.resolution) == ["5K", "4K", "1440", "1080", "1280"])
    #expect(PreviewTile.longEdge("up to 1080×1920 · AVerMedia") == 1920)
    #expect(PreviewTile.longEdge("no numbers") == 0)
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
