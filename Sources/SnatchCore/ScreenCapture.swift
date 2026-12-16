import CoreMedia
import CoreVideo
import Foundation
import ScreenCaptureKit
import VideoToolbox

public struct ScreenCaptureStats: Codable, Sendable {
    public var framesDelivered = 0
    /// Slots filled by repeating the previous frame because the screen didn't change. Normal, not a drop.
    public var framesRepeated = 0
    /// Slots that had no frame to write at all. Must stay 0.
    public var slotsMissed = 0
    public var slotsEmitted = 0
    /// Our copy pool was full, so a frame was written straight from ScreenCaptureKit's buffer (risks starving it).
    public var copyPoolExhausted = 0
    /// 10, or 8 when 10 was asked for and ScreenCaptureKit would not start with it (it refuses 10-bit on some Macs
    /// and displays, such as an Intel MacBook Pro driving an SDR monitor). nil in reports from before this was kept.
    public var bitDepth: Int?
    /// Frames in which the sharing icon was covered. nil when that wasn't asked for.
    public var iconsCovered: Int?
}

/// Captures one display, an area of it, or one window with ScreenCaptureKit and turns its change-driven frames into a constant frame rate.
/// The pacer emits exactly one frame per 1/fps slot measured from the take origin, repeating the last frame when idle.
public final class ScreenCapture: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    public enum Target: Sendable, Equatable {
        case display(CGDirectDisplayID, area: ScreenArea?)
        case window(CGWindowID)

        /// What to capture, and which part of it (in points).
        func filter(excludeSelf: Bool = false) async throws -> (SCContentFilter, part: CGRect?) {
            switch self {
            case .display(let id, let area):
                // onScreenWindowsOnly: true omits apps with no visible window right now; use false when hiding Snatch Cam
                // so a window opened or unminimised mid-take is still excluded.
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: !excludeSelf)
                guard let display = content.displays.first(where: { $0.displayID == id }) else {
                    throw SnatchError.notFound("the display is asleep or disconnected (id \(id))")
                }
                let k = SourceCatalog.pixelsPerPoint(id)
                let excluded = excludeSelf ? content.applications.filter { ScreenCapture.isSelfProcess($0.processID, bundleID: $0.bundleIdentifier) } : []
                let filter = excluded.isEmpty
                    ? SCContentFilter(display: display, excludingWindows: [])
                    : SCContentFilter(display: display, excludingApplications: excluded, exceptingWindows: [])
                return (filter,
                        area.map { CGRect(x: Double($0.x) / k, y: Double($0.y) / k, width: Double($0.width) / k, height: Double($0.height) / k) })
            case .window(let id):
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
                guard let window = content.windows.first(where: { $0.windowID == id }) else { throw SnatchError.notFound("the window is closed (id \(id))") }
                return (SCContentFilter(desktopIndependentWindow: window), nil)
            }
        }

        func configure(_ cfg: SCStreamConfiguration, part: CGRect?) {
            if let part { cfg.sourceRect = part }
            guard case .window = self else { return }
            cfg.ignoreShadowsSingleWindow = true   // only the window, edge to edge
            cfg.scalesToFit = true                 // resized during the take: it keeps filling the picture
        }
    }

    public static let appBundleID = "com.snatchcam.app"
    public static let cliBundleID = "com.snatchcam.cli"

    /// True for Snatch Cam itself (the bundled app, or this process when running an unbundled dev build of the app).
    static func isSelfProcess(_ pid: pid_t, bundleID: String?, selfPID: pid_t = getpid(), selfBundleID: String? = Bundle.main.bundleIdentifier) -> Bool {
        if bundleID == appBundleID { return true }
        if pid == selfPID, selfBundleID != cliBundleID { return true }
        return false
    }

    public let target: Target
    public let width: Int
    public let height: Int
    public let fps: Int32
    /// Whether Snatch Cam's own windows are left out of display captures.
    public let excludeSelf: Bool
    /// Exact slot length: 1/fps, or 1001/(fps·1000) to match an NTSC-rate camera (29.97, 59.94).
    public let frameDuration: CMTime
    let queue = DispatchQueue(label: "screen.capture", qos: .userInteractive)
    private var stream: SCStream?
    private var latest: CVPixelBuffer?
    private var sink: VideoFileWriter?
    private var origin: TakeOrigin?
    private var nextSlot: Int64 = 0
    private var timer: DispatchSourceTimer?
    private var lastEmitted: CVPixelBuffer?
    private var transfer: VTPixelTransferSession?
    private var pool: CVPixelBufferPool?
    /// Frames we may hold while the encoder is busy. ScreenCaptureKit itself only has 8 buffers.
    let copyPoolSize = 12
    private let _stats = Locked(ScreenCaptureStats())
    private let _latestPublic = Locked<CVPixelBuffer?>(nil)
    /// The newest frame (for previews). Safe from any thread.
    public var latestFrame: CVPixelBuffer? { _latestPublic.value }
    public var stats: ScreenCaptureStats { _stats.value }
    private let _failure = Locked<String?>(nil)
    /// Why the stream stopped on its own ("Stop sharing" in the menu bar, the display unplugged or asleep). From
    /// then on the pacer can only repeat the last picture.
    public var failure: String? { _failure.value }
    private let _firstFrameAt = Locked<CMTime?>(nil)
    public var firstFrameAt: CMTime? { _firstFrameAt.value }
    /// Set while we stop the stream ourselves, so that is not mistaken for a failure.
    private let stopping = Locked(false)

    /// Not on Intel: 10-bit capture starts there, but the encoder can't keep up with it. On a 2019 MacBook Pro (i9) 3072×1920
    /// at 60 fps stuttered and 4K at 60 hung, where 8-bit had no stalls.
    #if arch(x86_64)
    static let canKeepUpInTenBit = false
    #else
    static let canKeepUpInTenBit = true
    #endif

    /// Whether frames are 10-bit. Asked for at init; false on Intel, and after `start` if the stream would only start in 8-bit.
    public private(set) var tenBit: Bool
    /// Whether what is see-through in a window (its rounded corners) stays so. Always 8-bit: the 10-bit format has
    /// two bits for it, which would make the corners jagged.
    public let alpha: Bool
    /// Windows: paints the buttons back where macOS draws its sharing icon. `queue` only.
    private let iconCover: SharingIconCover?
    public init(_ target: Target, width: Int, height: Int, fps: Int32 = 60, ntsc: Bool = false, tenBit: Bool = true, alpha: Bool = false, coverIcon: Bool = false, excludeSelf: Bool = false) {
        self.alpha = alpha
        iconCover = coverIcon ? SharingIconCover() : nil
        if coverIcon { _stats.mutate { $0.iconsCovered = 0 } }
        self.target = target; self.width = width; self.height = height; self.fps = fps; self.excludeSelf = excludeSelf; self.tenBit = tenBit && !alpha && Self.canKeepUpInTenBit
        frameDuration = ntsc ? CMTime(value: 1001, timescale: fps * 1000) : CMTime(value: 1, timescale: fps)
    }

    public func start() async throws {
        let (filter, part) = try await target.filter(excludeSelf: excludeSelf)
        do {
            try await start(filter, part, tenBit: tenBit)
        } catch where tenBit {
            // "Start stream failed / The stream is nil": the 10-bit format isn't available here. 8-bit is.
            try await start(filter, part, tenBit: false)
            tenBit = false
        }
        _stats.mutate { $0.bitDepth = tenBit ? 10 : 8 }
    }

    private func start(_ filter: SCContentFilter, _ part: CGRect?, tenBit: Bool) async throws {
        let cfg = SCStreamConfiguration()
        cfg.width = width
        cfg.height = height
        target.configure(cfg, part: part)
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: fps)
        // RGB for 10-bit: ScreenCaptureKit's 10-bit YUV is always encoded with the Rec. 601 matrix, whatever `colorMatrix`
        // says (macOS 27), which turned pure red orange and green dull. The encoder converts it, to the matrix the file names.
        cfg.pixelFormat = tenBit ? kCVPixelFormatType_ARGB2101010LEPacked : alpha || iconCover != nil ? kCVPixelFormatType_32BGRA : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        cfg.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2
        // Not itur_709: macOS writes that with a gamma of about 2.4 and plays a Rec. 709 file back at about 1.96, so greys
        // came out too light (128 was shown as 146). sRGB has one curve, and its values are the ones on the screen.
        cfg.colorSpaceName = CGColorSpace.sRGB
        cfg.queueDepth = 8
        cfg.showsCursor = true
        cfg.capturesAudio = false
        let s = SCStream(filter: filter, configuration: cfg, delegate: self)
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await s.startCapture()
        stream = s
    }

    /// Begins writing at the take origin. Frames before t0 are pre-roll and only update `latest`.
    public func attach(_ writer: VideoFileWriter, origin: TakeOrigin) {
        queue.sync {
            sink = writer
            self.origin = origin
            nextSlot = 0
            let t = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
            let interval = frameDuration.seconds / 2
            t.schedule(deadline: .now(), repeating: interval, leeway: .microseconds(500))
            t.setEventHandler { [weak self] in
                guard let self else { return }
                // Fill idle slots, lagging 2 frames behind now so a late-arriving real frame still wins its slot.
                self.emit(upTo: HostClock.now() - CMTimeMultiply(self.frameDuration, multiplier: 2))
            }
            t.resume()
            timer = t
        }
    }

    public func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen,
              let infos = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = infos.first?[.status] as? Int,
              SCFrameStatus(rawValue: raw) == .complete,
              let pb = sb.imageBuffer else { return }
        // Counted once the frame is done with, in one go: a take starting in between would count one and not the other.
        var covered = false
        defer { _stats.mutate { $0.framesDelivered += 1; if covered { $0.iconsCovered = ($0.iconsCovered ?? 0) + 1 } } }
        _firstFrameAt.mutate { if $0 == nil { $0 = HostClock.now() } }
        Self.label(pb)
        let copy = copyOut(pb)
        if let iconCover {
            // Without a copy there is nothing to paint on (the original is ScreenCaptureKit's): the last picture stays.
            guard let copy else { return }
            let scale = (infos.first?[.scaleFactor] as? Double ?? 1) * (infos.first?[.contentScale] as? Double ?? 1)
            covered = iconCover.cover(copy, pixelsPerPoint: scale)
        }
        let frame = copy ?? pb
        _latestPublic.mutate { $0 = frame }
        // Slots strictly before this frame's time get the previous image.
        emit(upTo: sb.presentationTimeStamp - CMTime(value: 1, timescale: 1_000_000))
        latest = frame
    }

    /// Says what the pixels are. ScreenCaptureKit labels its 8-bit frames Rec. 709 even when they were asked for, and are,
    /// in sRGB, and its 10-bit ones not at all; the encoder converts from whatever the label says.
    static func label(_ pb: CVPixelBuffer) {
        CVBufferSetAttachment(pb, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(pb, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_sRGB, .shouldPropagate)
        // Colours are already multiplied by their transparency. ProRes 4444 multiplied them again, for dark edges.
        if CVPixelBufferGetPixelFormatType(pb) == kCVPixelFormatType_32BGRA {
            CVBufferSetAttachment(pb, kCVImageBufferAlphaChannelModeKey, kCVImageBufferAlphaChannelMode_PremultipliedAlpha, .shouldPropagate)
        }
        if CVPixelBufferIsPlanar(pb) {
            CVBufferSetAttachment(pb, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
        }
    }

    /// Copies a frame out of ScreenCaptureKit's small buffer pool (GPU blit) so encoder stalls never starve capture.
    private func copyOut(_ src: CVPixelBuffer) -> CVPixelBuffer? {
        if transfer == nil {
            VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &transfer)
        }
        if pool == nil {
            let attrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: CVPixelBufferGetPixelFormatType(src),
                kCVPixelBufferWidthKey as String: CVPixelBufferGetWidth(src),
                kCVPixelBufferHeightKey as String: CVPixelBufferGetHeight(src),
                kCVPixelBufferIOSurfacePropertiesKey as String: [:],
            ]
            CVPixelBufferPoolCreate(nil, nil, attrs as CFDictionary, &pool)
        }
        guard let transfer, let pool else { return nil }
        var dst: CVPixelBuffer?
        let aux = [kCVPixelBufferPoolAllocationThresholdKey as String: copyPoolSize] as CFDictionary
        guard CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, aux, &dst) == kCVReturnSuccess, let dst else {
            _stats.mutate { $0.copyPoolExhausted += 1 }
            return nil
        }
        guard VTPixelTransferSessionTransferImage(transfer, from: src, to: dst) == noErr else { return nil }
        CVBufferPropagateAttachments(src, dst)
        return dst
    }

    private func slotTime(_ n: Int64) -> CMTime? {
        origin.map { $0.host + CMTimeMultiply(frameDuration, multiplier: Int32(n)) }
    }

    private func emit(upTo t: CMTime) {
        guard let sink else { return }
        while let slot = slotTime(nextSlot), slot <= t {
            if let pb = latest {
                sink.appendVideo(pb, at: slot)
                let repeated = pb === lastEmitted
                _stats.mutate { $0.slotsEmitted += 1; if repeated { $0.framesRepeated += 1 } }
                lastEmitted = pb
            } else {
                _stats.mutate { $0.slotsMissed += 1 }
            }
            nextSlot += 1
        }
    }

    /// Stops writing without stopping the stream (a take that failed to start: monitoring carries on).
    public func detach() {
        queue.sync {
            timer?.cancel(); timer = nil
            sink = nil; origin = nil
            lastEmitted = nil
        }
    }

    /// Stops writing at `end` (filling any remaining slots) and stops the stream.
    public func stop(at end: CMTime) async {
        stopping.mutate { $0 = true }
        queue.sync {
            emit(upTo: end - CMTime(value: 1, timescale: 1_000_000))
            timer?.cancel(); timer = nil
            sink = nil
            lastEmitted = nil
        }
        _latestPublic.mutate { $0 = nil }
        try? await stream?.stopCapture()
        stream = nil
        // On the frames' queue: one that is still being copied has to be done with them.
        queue.sync {
            if let transfer { VTPixelTransferSessionInvalidate(transfer) }
            transfer = nil; pool = nil
        }
    }

    public func stream(_ stream: SCStream, didStopWithError error: Error) {
        guard !stopping.value else { return }
        let ns = error as NSError
        // -3817: the user chose "Stop sharing" in the menu bar.
        let why = ns.domain == SCStreamErrorDomain && ns.code == -3817 ? "screen sharing was stopped from the menu bar" : "screen capture stopped (\(ns.localizedDescription))"
        _failure.mutate { if $0 == nil { $0 = why } }
    }
}

extension Library {
    /// Whether Snatch Cam's own windows are left out of display and area recordings.
    public var hideSelf: Bool { (try? setting("hide_self")) == "on" }
    public func setHideSelf(_ on: Bool) throws { try setSetting("hide_self", on ? "on" : "off") }
}
