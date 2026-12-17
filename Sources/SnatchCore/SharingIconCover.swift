import CoreVideo
import Foundation

/// macOS draws a "this window is being shared" icon over the close, minimise and zoom buttons of a window that is
/// captured, and the capture has it too. This paints the buttons back, in the frame, before it is encoded.
///
/// The icon is found by its drawing, in every frame: it has no fixed place (apps move their buttons), and it goes away
/// in full screen. Where it isn't found nothing is painted. Not thread-safe: one per capture, on its queue.
final class SharingIconCover {
    /// The monitor and person in the icon, at 2 pixels per point, 0–15. Its top left is (-9, -6.5) points from the
    /// icon's middle. White on purple, or dark on grey: only the shape counts.
    static let glyph = [
        "333333333333333333333333333333333333333333", "33337effffffffffffffffffffffffe83333333333",
        "3337ffffffffffffffffffffffffffff9333333333", "333efffddddddddddddddddddddddffff333333333",
        "333fff433333333333333333333333fff433333333", "333ffe335555555555555555555533bff533333333",
        "333ffe3577777777777777777777538ce533333333", "333ffe357777777777777777777743333333333333",
        "333ffe357777777777777777776439dd8333333433", "333ffe3577777777777777777744effffb34433343",
        "344ffe4578777777777777777649ffffff64344434", "444ffe458888788777788777754effffffb4444444",
        "444ffe458888788787888887854fffffffc4444444", "444ffe458888888888888888864dffffffa4444444",
        "444ffe4588888888888888888747ffffff44444444", "444ffe45888888888888888888549ffff744444444",
        "444ffe458888888888888888888445884444444444", "444ffe458888888888888888864444444444444444",
        "444ffe458888888888888887545afffffe94444444", "444ffe45888888888888888549ffffffffff744444",
        "444fff445555555555555554affffffffffff84444", "444fff644444444444444447ffffffffffffff5444",
        "444efffffffffffffffffb4effffffffffffffa444", "4447fffffffffffffffffa4fffffffffffffffd444",
        "44446dfffffffffffffffa49ffffffffffffff7444",
    ].map { $0.compactMap { Float($0.hexDigitValue ?? 0) } }

    /// The icon and the buttons under it, in points. Apps built for older versions of macOS have the small ones.
    struct Style: Equatable {
        var halfWidth: Double, halfHeight = 10.0, radius: Double, pitch: Double
        var glossy: Bool
        static let large = Style(halfWidth: 33, radius: 7, pitch: 23, glossy: true)
        static let small = Style(halfWidth: 26, radius: 6, pitch: 20, glossy: false)
    }

    /// Where the icon is in a frame: its middle, in pixels.
    struct Place: Equatable { var x: Double, y: Double; var style: Style }

    /// How far from the window's top left its middle can be, in points.
    private static let reach = (x: 110.0, y: 60.0)

    private var scale = 0.0
    /// Every pixel of the drawing, and one per point to look around with: a frame without the icon is searched whole.
    private var fine = Template(), coarse = Template()
    private var last: Place?
    /// Where the drawing in it is: not quite the middle.
    private var drawing = (x: 0.0, y: 0.0)
    /// What the icon looked like around `last`, to know it again with the pointer on top of it.
    private var seen: [SIMD4<Float>] = []

    /// Covers the icon if the frame has it. `pixelsPerPoint`: of the window in this frame. `origin`: the window's top
    /// left, in pixels. True when it was there.
    @discardableResult
    func cover(_ pb: CVPixelBuffer, pixelsPerPoint s: Double, origin: CGPoint = .zero) -> Bool {
        guard s >= 0.5, s <= 8, let px = Pixels(pb) else { return false }
        guard CVPixelBufferLockBaseAddress(pb, []) == kCVReturnSuccess else { return false }
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return false }
        let frame = Frame(px: px, base: base.assumingMemoryBound(to: UInt32.self))
        if s != scale {
            scale = s; last = nil; seen = []
            fine = Template(pixelsPerPoint: s, step: 1)
            coarse = Template(pixelsPerPoint: s, step: max(1, Int(s.rounded())))
        }
        guard let place = stillThere(frame) ?? find(frame, origin: origin) ?? underThePointer(frame) else { last = nil; return false }
        paint(frame, place)
        return true
    }

    // MARK: Finding it

    private func stillThere(_ f: Frame) -> Place? {
        guard let last else { return nil }
        guard score(f, drawing.x, drawing.y, fine) >= accepted else { return nil }
        remember(f, last)
        return last
    }

    /// The pointer covers a part of it; the rest is as it was. Asked after looking for it anew: most of what is seen
    /// is the plain pill, which still matches when the icon has moved a little.
    private func underThePointer(_ f: Frame) -> Place? {
        guard let last else { return nil }
        let now = samples(f, last)
        let same = zip(now, seen).filter { d in let e = abs(d.0 - d.1); return max(e.x, e.y, e.z) < 0.05 }.count
        return same * 2 >= seen.count && !seen.isEmpty ? last : nil
    }

    /// The large icon scores 0.98 and over, the small one 0.85 (0.73 at 1 pixel per point); title bars without it at most 0.64.
    private var accepted: Float { scale < 1.75 ? 0.69 : 0.76 }

    private func find(_ f: Frame, origin: CGPoint) -> Place? {
        // One pixel per point first, side by side in memory: this runs on every frame that has no icon.
        let step = coarse.step, ox = max(0, Int(origin.x)), oy = max(0, Int(origin.y))
        let columns = min(Int(Self.reach.x * scale), f.px.width - ox) / step, rows = min(Int(Self.reach.y * scale), f.px.height - oy) / step
        guard columns >= coarse.columns, rows >= coarse.rows else { return nil }
        var small = [Float](repeating: 0, count: columns * rows)
        for y in 0..<rows { for x in 0..<columns { small[y * columns + x] = f.luma(ox + x * step, oy + y * step) } }
        var near: [(score: Float, x: Int, y: Int)] = []
        for y in 0...rows - coarse.rows {
            for x in 0...columns - coarse.columns {
                let c = coarseScore(small, columns, x, y)
                if c >= 0.5 { near.append((c, ox + x * step, oy + y * step)) }
            }
        }
        var exact: (score: Float, x: Double, y: Double) = (0, 0, 0)
        for n in near.sorted(by: { $0.score > $1.score }).prefix(4) {
            for y in n.y - step...n.y + step {
                for x in n.x - step...n.x + step {
                    let (mx, my) = (Double(x) + 9 * scale, Double(y) + 6.5 * scale), c = score(f, mx, my, fine)
                    if c > exact.score { exact = (c, mx, my) }
                }
            }
        }
        guard exact.score >= accepted else { return nil }
        // How wide it is: between the two widths there is icon, or title bar already.
        func at(_ dx: Double) -> SIMD4<Float> { f[Int(exact.x + dx * scale), Int(exact.y)] }
        func apart(_ a: SIMD4<Float>, _ b: SIMD4<Float>) -> Float { let e = abs(a - b); return max(e.x, e.y, e.z) }
        let inside = apart(at(-29), at(-20)) + apart(at(29), at(20)), outside = apart(at(-29), at(-36)) + apart(at(29), at(36))
        let style = inside < outside ? Style.large : .small
        let place = Place(x: middle(f, exact.x, style.halfWidth, 12) { f[$0, Int(exact.y)] },
                          y: middle(f, exact.y, style.halfHeight, 4) { f[Int(exact.x - 16 * scale), $0] }, style: style)
        last = place
        drawing = (exact.x, exact.y)
        remember(f, place)
        return place
    }

    /// The middle of the icon along a line through it. The drawing in it isn't in the same spot on every version of macOS.
    /// `from` is the middle by the drawing; it stays when the ends aren't where an icon of this size has them.
    private func middle(_ f: Frame, _ from: Double, _ half: Double, _ clear: Double, _ at: (Int) -> SIMD4<Float>) -> Double {
        func end(_ way: Int) -> Int? {
            let start = Int(from + Double(way) * clear * scale), inside = at(start)
            for i in 0...Int((half + 4 - clear) * scale) {
                let e = abs(at(start + way * i) - inside)
                if max(e.x, e.y, e.z) > 0.06 { return start + way * i }
            }
            return nil
        }
        guard let a = end(-1), let b = end(1), abs(Double(b - a - 1) - 2 * half * scale) <= 5 * scale else { return from }
        let found = Double(a + b + 1) / 2
        return abs(found - from) <= 2.5 * scale ? found : from
    }

    private func remember(_ f: Frame, _ p: Place) { seen = samples(f, p) }

    private func samples(_ f: Frame, _ p: Place) -> [SIMD4<Float>] {
        var out: [SIMD4<Float>] = []
        for dy in stride(from: -7.0, through: 7, by: 3.5) {
            for dx in stride(from: -(p.style.halfWidth - 7), through: p.style.halfWidth - 7, by: 4) { out.append(f[Int(p.x + dx * scale), Int(p.y + dy * scale)]) }
        }
        return out
    }

    /// How much the picture around (x, y) is like the drawing, 0–1, whatever its colours (normalised correlation).
    private func score(_ f: Frame, _ x: Double, _ y: Double, _ t: Template) -> Float {
        let x0 = Int((x - 9 * scale).rounded()), y0 = Int((y - 6.5 * scale).rounded())
        guard x0 >= 0, y0 >= 0, x0 + t.columns * t.step <= f.px.width, y0 + t.rows * t.step <= f.px.height else { return 0 }
        var sum: Float = 0, squares: Float = 0, product: Float = 0, i = 0
        t.values.withUnsafeBufferPointer { values in
            for r in 0..<t.rows {
                for c in 0..<t.columns {
                    let v = f.luma(x0 + c * t.step, y0 + r * t.step)
                    sum += v; squares += v * v; product += v * values[i]
                    i += 1
                }
            }
        }
        let n = Float(i), spread = squares - sum * sum / n
        guard spread / n > 0.0001 else { return 0 }   // flat: nothing is drawn there
        return abs(product) / spread.squareRoot()
    }

    /// The same for `coarse`, four pixels at a time.
    private func coarseScore(_ picture: [Float], _ width: Int, _ x: Int, _ y: Int) -> Float {
        var sum = SIMD4<Float>(), squares = SIMD4<Float>(), product = SIMD4<Float>()
        picture.withUnsafeBufferPointer { p in
            coarse.values.withUnsafeBufferPointer { t in
                for r in 0..<coarse.rows {
                    let a = UnsafeRawPointer(p.baseAddress! + (y + r) * width + x), b = UnsafeRawPointer(t.baseAddress! + r * coarse.columns)
                    for c in stride(from: 0, to: coarse.columns * 4, by: 16) {
                        let v = a.loadUnaligned(fromByteOffset: c, as: SIMD4<Float>.self)
                        sum += v; squares += v * v; product += v * b.loadUnaligned(fromByteOffset: c, as: SIMD4<Float>.self)
                    }
                }
            }
        }
        let n = Float(coarse.columns * coarse.rows), all = sum.sum(), spread = squares.sum() - all * all / n
        return spread / n > 0.0001 ? abs(product.sum()) / spread.squareRoot() : 0
    }

    /// The drawing as one frame pixel in `step` sees it, with mean 0 and length 1.
    private struct Template {
        var values: [Float] = [], columns = 0, rows = 0, step = 1

        init() {}
        init(pixelsPerPoint s: Double, step: Int) {
            let g = SharingIconCover.glyph, k = 2 / s
            self.step = step
            columns = Int(21 * s) / step
            if step > 1 || s < 1.5 { columns &= ~3 }   // `coarseScore` takes four at a time
            rows = Int(12.5 * s) / step
            for r in 0..<rows {
                for c in 0..<columns {
                    var v: Float = 0
                    for (a, b) in [(0.25, 0.25), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75)] {
                        v += g[min(g.count - 1, Int((Double(r * step) + a) * k))][min(g[0].count - 1, Int((Double(c * step) + b) * k))]
                    }
                    values.append(v)
                }
            }
            guard !values.isEmpty else { return }
            let mean = values.reduce(0, +) / Float(values.count)
            let length = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) }.squareRoot()
            values = values.map { ($0 - mean) / length }
        }
    }

    // MARK: Painting

    private func paint(_ f: Frame, _ p: Place) {
        let st = p.style
        // A point more on each side: the icon's edge is soft.
        let x0 = Int((p.x - (st.halfWidth + 1) * scale).rounded()), x1 = Int((p.x + (st.halfWidth + 1) * scale).rounded())
        let y0 = Int((p.y - (st.halfHeight + 1) * scale).rounded()), y1 = Int((p.y + (st.halfHeight + 1) * scale).rounded())
        // The title bar, from what is left and right of the icon.
        let across = f[x0 - 1, Int(p.y)] - f[x1 + 1, Int(p.y)]
        for y in max(0, y0)...min(f.px.height - 1, max(0, y1)) {
            let right = f[x1 + 1, y]
            var left = f[x0 - 1, y]
            // Near the top the pixel on the left can be on the window's rounded corner: then go by the one on the right.
            if y < Int(p.y) {
                let expected = right + across, e = abs(left - expected)
                if max(e.x, e.y, e.z, e.w) > 0.02 { left = expected }
            }
            for x in max(0, x0)...min(f.px.width - 1, max(0, x1)) {
                f[x, y] = left + (right - left) * (Float(x - x0 + 1) / Float(x1 - x0 + 2))
            }
        }
        let colours: [SIMD4<Float>] = st.glossy ? [[242, 82, 71, 255], [253, 187, 0, 255], [52, 192, 0, 255]]
                                                : [[255, 95, 87, 255], [254, 188, 46, 255], [40, 200, 64, 255]]
        let r = st.radius * scale, white = SIMD4<Float>(repeating: 1)
        for (i, colour) in colours.enumerated() {
            let cx = p.x + Double(i - 1) * st.pitch * scale, cy = p.y
            for y in Int(cy - r - 1)...Int(cy + r + 1) {
                for x in Int(cx - r - 1)...Int(cx + r + 1) {
                    let dx = Double(x) + 0.5 - cx, dy = Double(y) + 0.5 - cy, d = (dx * dx + dy * dy).squareRoot()
                    let covers = Float(min(1, max(0, r - d + 0.5)))
                    guard covers > 0 else { continue }
                    var c = colour / 255
                    if st.glossy {
                        let rim = max(0, 1 - (r - d) / scale) * abs(dy) / r
                        let glow = max(0, 1 - (dx * dx + (dy - r * 0.5) * (dy - r * 0.5)).squareRoot() / (r * 0.6))
                        c += (white - c) * Float(min(0.5, rim * 0.5 + glow * 0.2))
                    }
                    f[x, y] += (c - f[x, y]) * covers
                }
            }
        }
    }

    // MARK: Pixels

    /// The two layouts covered windows are captured in: four bytes a pixel, in 8 or 10 bits.
    private struct Pixels {
        let width: Int, height: Int, row: Int, tenBit: Bool
        init?(_ pb: CVPixelBuffer) {
            switch CVPixelBufferGetPixelFormatType(pb) {
            case kCVPixelFormatType_32BGRA: tenBit = false
            case kCVPixelFormatType_ARGB2101010LEPacked: tenBit = true
            default: return nil
            }
            width = CVPixelBufferGetWidth(pb); height = CVPixelBufferGetHeight(pb); row = CVPixelBufferGetBytesPerRow(pb) / 4
            guard width > 0, height > 0 else { return nil }
        }
    }

    private struct Frame {
        let px: Pixels
        let base: UnsafeMutablePointer<UInt32>

        @inline(__always) func luma(_ x: Int, _ y: Int) -> Float {
            let v = base[y * px.row + x]
            return px.tenBit ? Float((v >> 20 & 1023) + 2 * (v >> 10 & 1023) + (v & 1023)) / 4092 : Float((v >> 16 & 255) + 2 * (v >> 8 & 255) + (v & 255)) / 1020
        }

        /// Red, green, blue, alpha, 0–1. Outside the frame: the nearest pixel, and writing does nothing.
        subscript(x: Int, y: Int) -> SIMD4<Float> {
            get {
                let v = base[min(px.height - 1, max(0, y)) * px.row + min(px.width - 1, max(0, x))]
                return px.tenBit ? [Float(v >> 20 & 1023) / 1023, Float(v >> 10 & 1023) / 1023, Float(v & 1023) / 1023, Float(v >> 30) / 3]
                                 : [Float(v >> 16 & 255) / 255, Float(v >> 8 & 255) / 255, Float(v & 255) / 255, Float(v >> 24) / 255]
            }
            nonmutating set {
                guard x >= 0, y >= 0, x < px.width, y < px.height else { return }
                func n(_ f: Float, _ top: Float) -> UInt32 { UInt32(min(1, max(0, f)) * top + 0.5) }
                base[y * px.row + x] = px.tenBit ? n(newValue.w, 3) << 30 | n(newValue.x, 1023) << 20 | n(newValue.y, 1023) << 10 | n(newValue.z, 1023)
                                                 : n(newValue.w, 255) << 24 | n(newValue.x, 255) << 16 | n(newValue.y, 255) << 8 | n(newValue.z, 255)
            }
        }
    }
}

private func abs(_ v: SIMD4<Float>) -> SIMD4<Float> { v.replacing(with: -v, where: v .< 0) }
