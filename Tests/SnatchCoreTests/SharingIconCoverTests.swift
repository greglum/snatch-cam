import CoreVideo
import Testing
@testable import SnatchCore

/// A window's top left corner with a title bar, and the sharing icon macOS draws there.
private struct Corner {
    var scale = 2, tenBit = false
    /// The icon's middle, in points; nil = none.
    var icon: (x: Int, y: Int)? = (39, 16)
    var style = SharingIconCover.Style.large
    /// The icon's colour and its drawing's, and the title bar's.
    var pill = [95, 95, 225], drawing = [255, 255, 255], bar = [30, 31, 33]
    /// How far the drawing is from the icon's middle, in pixels: not the same on every macOS.
    var shift = 0
    /// The window's corner is round, with this radius in points.
    var corner = 0.0
    /// The pointer, as a white block: its top left and size in points.
    var pointer: (x: Int, y: Int, w: Int, h: Int)?

    func draw() -> CVPixelBuffer {
        var pb: CVPixelBuffer?
        CVPixelBufferCreate(nil, 200 * scale, 90 * scale, tenBit ? kCVPixelFormatType_ARGB2101010LEPacked : kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pb)
        CVPixelBufferLockBaseAddress(pb!, [])
        let px = CVPixelBufferGetBaseAddress(pb!)!.assumingMemoryBound(to: UInt32.self), row = CVPixelBufferGetBytesPerRow(pb!) / 4
        for y in 0..<90 * scale {
            for x in 0..<200 * scale {
                var c = bar
                if let icon {
                    let dx = (Double(x) + 0.5) / Double(scale) - Double(icon.x), dy = (Double(y) + 0.5) / Double(scale) - Double(icon.y)
                    let straight = max(0, abs(dx) - (style.halfWidth - style.halfHeight))
                    if (straight * straight + dy * dy).squareRoot() <= style.halfHeight { c = pill }
                    let gx = Int(((dx - Double(shift) / Double(scale) + 9) * 2).rounded(.down)), gy = Int(((dy + 6.5) * 2).rounded(.down)), g = SharingIconCover.glyph
                    if gy >= 0, gy < g.count, gx >= 0, gx < g[0].count, g[gy][gx] > 4 {
                        let k = (Double(g[gy][gx]) - 4) / 11
                        c = zip(pill, drawing).map { Int(Double($0) + (Double($1) - Double($0)) * k) }
                    }
                }
                if let p = pointer, x / scale >= p.x, x / scale < p.x + p.w, y / scale >= p.y, y / scale < p.y + p.h { c = [255, 255, 255] }
                var alpha = 1.0
                let cx = corner - (Double(x) + 0.5) / Double(scale), cy = corner - (Double(y) + 0.5) / Double(scale)
                if cx > 0, cy > 0 { alpha = min(1, max(0, (corner - (cx * cx + cy * cy).squareRoot()) * Double(scale) + 0.5)) }
                c = c.map { Int(Double($0) * alpha) }
                let v = c.map { UInt32(tenBit ? $0 * 1023 / 255 : $0) }
                px[y * row + x] = tenBit ? 3 << 30 | v[0] << 20 | v[1] << 10 | v[2] : UInt32(alpha * 255) << 24 | v[0] << 16 | v[1] << 8 | v[2]
            }
        }
        CVPixelBufferUnlockBaseAddress(pb!, [])
        return pb!
    }
}

private func pixels(_ pb: CVPixelBuffer) -> [[Int]] {
    CVPixelBufferLockBaseAddress(pb, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
    let px = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: UInt32.self), row = CVPixelBufferGetBytesPerRow(pb) / 4
    let ten = CVPixelBufferGetPixelFormatType(pb) == kCVPixelFormatType_ARGB2101010LEPacked
    return (0..<CVPixelBufferGetHeight(pb)).flatMap { y in (0..<CVPixelBufferGetWidth(pb)).map { x in
        let v = px[y * row + x]
        return ten ? [Int(v >> 20 & 1023) / 4, Int(v >> 10 & 1023) / 4, Int(v & 1023) / 4] : [Int(v >> 16 & 255), Int(v >> 8 & 255), Int(v & 255)]
    } }
}

private func at(_ pb: CVPixelBuffer, _ x: Int, _ y: Int, _ scale: Int) -> [Int] { pixels(pb)[(y * CVPixelBufferGetWidth(pb) + x) * scale] }
private func close(_ a: [Int], _ b: [Int]) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) <= 30 } }

@Test func theSharingIconIsCoveredByTheButtons() {
    let grey = ([63, 63, 63], [32, 32, 32])
    for (corner, pitch) in [(Corner(), 23), (Corner(tenBit: true), 23), (Corner(scale: 1), 23), (Corner(icon: (50, 32)), 23),
                            (Corner(icon: (37, 14), style: .small, pill: grey.0, drawing: grey.1), 20),
                            (Corner(scale: 1, icon: (37, 14), style: .small, pill: grey.0, drawing: grey.1), 20)] {
        let pb = corner.draw(), (x, y) = corner.icon!, s = corner.scale
        #expect(SharingIconCover().cover(pb, pixelsPerPoint: Double(s)), "\(corner)")
        #expect(close(at(pb, x - pitch, y, s), [244, 88, 78]) && close(at(pb, x, y, s), [253, 190, 20]) && close(at(pb, x + pitch, y, s), corner.style == .large ? [60, 197, 15] : [40, 200, 64]), "\(corner)")
        // Between the buttons, and at the icon's end: title bar again.
        for dx in [-pitch / 2, pitch / 2, Int(corner.style.halfWidth)] {
            #expect(zip(at(pb, x + dx, y, s), corner.bar).allSatisfy { abs($0 - $1) <= 2 }, "\(corner) \(dx)")
        }
    }
}

/// Full screen, and apps that draw something else there: nothing may be painted.
@Test func aFrameWithoutTheIconIsLeftAlone() {
    let cover = SharingIconCover()
    cover.cover(Corner().draw(), pixelsPerPoint: 2)   // it was there a moment ago
    let plain = Corner(icon: nil).draw(), block = Corner(icon: nil, pointer: (x: 20, y: 8, w: 30, h: 14)).draw()
    for pb in [plain, block] {
        let before = pixels(pb)
        #expect(!cover.cover(pb, pixelsPerPoint: 2))
        #expect(pixels(pb) == before)
    }
}

@Test func theIconStaysCoveredUnderThePointerAndWhenItMoves() {
    let cover = SharingIconCover()
    #expect(cover.cover(Corner().draw(), pixelsPerPoint: 2))
    let pointed = Corner(pointer: (x: 34, y: 12, w: 12, h: 18)).draw()
    #expect(cover.cover(pointed, pixelsPerPoint: 2))
    #expect(close(at(pointed, 16, 16, 2), [244, 88, 78]))
    let moved = Corner(icon: (50, 40)).draw()
    #expect(cover.cover(moved, pixelsPerPoint: 2))
    #expect(close(at(moved, 27, 40, 2), [244, 88, 78]))
}

/// The fill took its colour from the window's rounded corner, which drew a line across the title bar.
@Test(arguments: [1, 2]) func aRoundCornerLeavesNoLine(scale: Int) {
    let pb = Corner(scale: scale, corner: 16).draw()
    #expect(SharingIconCover().cover(pb, pixelsPerPoint: Double(scale)))
    CVPixelBufferLockBaseAddress(pb, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
    let px = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: UInt32.self), row = CVPixelBufferGetBytesPerRow(pb) / 4
    let off = (0..<30 * scale).filter { y in
        let v = px[y * row + 28 * scale]   // between the first two buttons
        return v >> 24 < 253 || abs(Int(v >> 16 & 255) - 30) > 3
    }
    #expect(off.isEmpty, "rows \(off)")
}

@Test(arguments: [-3, -1, 2]) func theButtonsGoByTheIconNotItsDrawing(shift: Int) {
    let pb = Corner(shift: shift).draw()
    #expect(SharingIconCover().cover(pb, pixelsPerPoint: 2))
    let all = pixels(pb), w = CVPixelBufferGetWidth(pb)
    let red = (0..<w).filter { let c = all[32 * w + $0]; return c[0] > 200 && c[1] < 130 && c[2] < 130 }
    #expect(red.first == 18 && red.last == 45)   // 14 points wide around 16
}

@Test func theIconIsFollowedWhenItMovesALittle() {
    let grey = ([63, 63, 63], [32, 32, 32])
    for (from, to, pitch) in [(Corner(), Corner(icon: (47, 16)), 23),
                              (Corner(icon: (37, 14), style: .small, pill: grey.0, drawing: grey.1),
                               Corner(icon: (37, 20), style: .small, pill: grey.0, drawing: grey.1), 20)] {
        let cover = SharingIconCover()
        #expect(cover.cover(from.draw(), pixelsPerPoint: 2))
        // Most of what was seen at the old place is the plain pill, and still is: it is not the pointer on it.
        let moved = to.draw(), (x, y) = to.icon!
        #expect(cover.cover(moved, pixelsPerPoint: 2))
        #expect(close(at(moved, x - pitch, y, 2), [244, 88, 78]) && close(at(moved, x, y, 2), [253, 190, 20]), "\(to)")
    }
}
