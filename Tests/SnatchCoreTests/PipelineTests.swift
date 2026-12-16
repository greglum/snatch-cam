import AudioToolbox
import AVFoundation
import CoreMedia
import Foundation
import Testing
@testable import SnatchCore

// Capture pipeline: writers, timecode, and the take session's lifecycle. No devices are opened.

private func le<T: FixedWidthInteger>(_ d: Data, _ offset: Int, as: T.Type) -> T {
    d.subdata(in: offset..<offset + MemoryLayout<T>.size).withUnsafeBytes { $0.loadUnaligned(as: T.self) }
}

private func tag(_ d: Data, _ offset: Int) -> String { String(decoding: d.subdata(in: offset..<offset + 4), as: UTF8.self) }

/// A take origin at a given time of day (local), `host` seconds on the host clock.
private func origin(hour: Int, minute: Int = 0, second: Int = 0, host: Double = 100) -> TakeOrigin {
    let day = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_750_000_000))
    return TakeOrigin(host: CMTime(seconds: host, preferredTimescale: 1_000_000_000), wall: day.addingTimeInterval(Double(hour * 3600 + minute * 60 + second)))
}

// MARK: - WAV

@Test func wavHasRoomForRF64AndStartsAtTheOrigin() throws {
    let dir = tempDir()
    let url = dir.appendingPathComponent("MIC.wav")
    let o = origin(hour: 15)
    let w = WavWriter(url: url, origin: o)
    // 0.5 s of audio starting 0.25 s after t0: the file is padded so sample 0 is t0.
    w.append(floatBuffer([Float](repeating: 0.5, count: 24_000), pts: 100.25))
    let sum = w.finish(at: CMTime(seconds: 101, preferredTimescale: 1_000_000_000))
    #expect(sum.wroteFile && sum.failure == nil)
    #expect(sum.paddedFrames == 12_000)
    #expect(sum.tailPaddedFrames == 12_000)   // 0.75 s of timeline, the take ended at 1.0 s
    let d = try Data(contentsOf: url)
    #expect(tag(d, 0) == "RIFF" && tag(d, 12) == "JUNK")
    #expect(le(d, 16, as: UInt32.self) == 28)
    let dataAt = d.range(of: Data("data".utf8))!.lowerBound
    #expect(le(d, dataAt + 4, as: UInt32.self) == 48_000 * 4)
    #expect(d.count == dataAt + 8 + 48_000 * 4)
    #expect(Int(le(d, 4, as: UInt32.self)) == d.count - 8)
    // Recovery reads the same layout.
    #expect(abs(try Recovery.fixWav(url) - 1.0) < 1e-9)
}

@Test func wavSizesPast4GiBBecomeRF64() throws {
    let dir = tempDir()
    let url = dir.appendingPathComponent("LONG.wav")
    let w = WavWriter(url: url, origin: origin(hour: 9))
    w.append(floatBuffer([Float](repeating: 0, count: 480), pts: 100))
    _ = w.finish(at: CMTime(seconds: 100.01, preferredTimescale: 1_000_000_000))
    // An interrupted take of 5 GiB: the header still says what the last patch did. (Sparse: no real disk is used.)
    let head = try Data(contentsOf: url)
    let dataAt = head.range(of: Data("data".utf8))!.lowerBound
    let bytes: UInt64 = 5 << 30
    let h = try FileHandle(forUpdating: url)
    try h.truncate(atOffset: UInt64(dataAt + 8) + bytes + 2)   // and half a frame of junk at the end
    try h.close()

    let seconds = try Recovery.fixWav(url)   // used to trap here, at every launch
    #expect(abs(seconds - Double(bytes / 4) / 48_000) < 1e-6)
    let r = try FileHandle(forReadingFrom: url)
    let d = try r.read(upToCount: dataAt + 8)!
    try r.close()
    #expect(tag(d, 0) == "RF64" && tag(d, 12) == "ds64")
    #expect(le(d, 4, as: UInt32.self) == UInt32.max)
    #expect(le(d, 20, as: UInt64.self) == UInt64(dataAt) + bytes)        // RIFF size
    #expect(le(d, 28, as: UInt64.self) == bytes)                         // data size
    #expect(le(d, 36, as: UInt64.self) == bytes / 4)                     // sample frames
    #expect(le(d, dataAt + 4, as: UInt32.self) == UInt32.max)
}

@Test func fixWavNeverTrapsOnBadHeaders() throws {
    let dir = tempDir()
    func wav(blockAlign: UInt16, rate: UInt32) -> URL {
        var h = Data()
        func u16(_ v: UInt16) { var x = v.littleEndian; h.append(Data(bytes: &x, count: 2)) }
        func u32(_ v: UInt32) { var x = v.littleEndian; h.append(Data(bytes: &x, count: 4)) }
        h.append(Data("RIFF".utf8)); u32(0); h.append(Data("WAVE".utf8))
        h.append(Data("fmt ".utf8)); u32(16); u16(1); u16(2); u32(rate); u32(0); u16(blockAlign); u16(24)
        h.append(Data("data".utf8)); u32(0)
        h.append(Data(count: 600))
        let url = dir.appendingPathComponent("bad-\(blockAlign)-\(rate).wav")
        try! h.write(to: url)
        return url
    }
    #expect(throws: (any Error).self) { try Recovery.fixWav(wav(blockAlign: 0, rate: 48_000)) }   // divided by zero
    #expect(throws: (any Error).self) { try Recovery.fixWav(wav(blockAlign: 6, rate: 0)) }
    // An old file (no reserved chunk) with an odd data length gets its pad byte.
    let odd = wav(blockAlign: 3, rate: 48_000)
    let h = try FileHandle(forUpdating: odd); try h.truncate(atOffset: 44 + 9); try h.close()
    _ = try Recovery.fixWav(odd)
    let d = try Data(contentsOf: odd)
    #expect(d.count == 44 + 9 + 1)
    #expect(le(d, 40, as: UInt32.self) == 9 && le(d, 4, as: UInt32.self) == UInt32(d.count - 8))
}

@Test func wavWriteFailureIsKeptNotFatal() throws {
    // The folder is gone (drive unplugged): the writer must say so, once, and not crash or retry forever.
    let url = tempDir().appendingPathComponent("gone/MIC.wav")
    let w = WavWriter(url: url, origin: origin(hour: 9))
    for i in 0..<5 { w.append(floatBuffer([Float](repeating: 0, count: 480), pts: 100 + Double(i) * 0.01)) }
    let sum = w.finish(at: CMTime(seconds: 101, preferredTimescale: 1_000_000_000))
    #expect(sum.failure != nil)
    #expect(w.failure != nil)
}

// MARK: - Timecode

@Test func ntscTimecodeAndWavTimeReferenceAgree() throws {
    let o = origin(hour: 15)
    // Whole rates: the label is the wall clock.
    #expect(o.timecodeString(rate: 30) == "15:00:00:00")
    #expect(o.timecodeFrame(rate: 30) == 54_000 * 30)
    // 29.97: real frames since midnight, so the non-drop label runs 0.1% (54 s by 3 pm) behind the clock.
    let frame = o.timecodeFrame(rate: 29.97)
    #expect(frame == Int((54_000.0 * 30_000 / 1001).rounded(.down)))
    #expect(o.timecodeString(rate: 29.97) == "14:59:06:01")
    // An editor turns the WAV's reference back into frames at the timeline rate: it must be the movie's frame.
    for rate in [29.97, 59.94, 30, 60, 25, 24] {
        let o2 = origin(hour: 15, minute: 12, second: 7)
        let exact = TakeOrigin.exactRate(rate)
        let samples = (o2.timeReferenceSeconds(rate: rate) * 48_000).rounded()
        #expect(Int((samples / 48_000 * exact + 0.01).rounded(.down)) == o2.timecodeFrame(rate: rate))
    }
    #expect(TakeSession.isNTSC(29.97) && TakeSession.isNTSC(59.94) && TakeSession.isNTSC(30_000.0 / 1001))
    #expect(!TakeSession.isNTSC(30) && !TakeSession.isNTSC(7.5) && !TakeSession.isNTSC(12.5) && !TakeSession.isNTSC(25))

    // The WAV carries that reference in bext.
    let url = tempDir().appendingPathComponent("A.wav")
    let w = WavWriter(url: url, origin: o, timeReferenceSeconds: o.timeReferenceSeconds(rate: 29.97))
    w.append(floatBuffer([Float](repeating: 0, count: 480), pts: 100))
    _ = w.finish(at: CMTime(seconds: 100.01, preferredTimescale: 1_000_000_000))
    let d = try Data(contentsOf: url)
    let bext = d.range(of: Data("bext".utf8))!.lowerBound + 8
    let ref = le(d, bext + 256 + 32 + 32 + 10 + 8, as: UInt64.self)
    #expect(ref == UInt64((Double(frame) * 1001 / 30_000 * 48_000).rounded()))
}

// MARK: - Movie writer

private func grayFrame(_ w: Int, _ h: Int) -> CVPixelBuffer {
    var pb: CVPixelBuffer?
    CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pb)
    CVPixelBufferLockBaseAddress(pb!, [])
    for plane in 0..<2 {
        memset(CVPixelBufferGetBaseAddressOfPlane(pb!, plane), 128, CVPixelBufferGetBytesPerRowOfPlane(pb!, plane) * CVPixelBufferGetHeightOfPlane(pb!, plane))
    }
    CVPixelBufferUnlockBaseAddress(pb!, [])
    return pb!
}

@Test func movieAudioKeepsItsPlaceAcrossALongDropout() async throws {
    let url = tempDir().appendingPathComponent("CAM.mov")
    let o = origin(hour: 10)
    var spec = VideoSpec(width: 320, height: 240, fps: 30, bitrate: 1_000_000, tenBit: false)
    spec.codec = .h264
    let w = try VideoFileWriter(url: url, spec: spec, audioTracks: [(name: "MIC", channels: 1)], origin: o)
    let frame = grayFrame(320, 240)
    for i in 0..<120 { w.appendVideo(frame, at: o.host + CMTime(value: CMTimeValue(i), timescale: 30)) }
    // The mic delivers 0–1 s, drops out for 2 s (the drift corrector jumps its timestamps), then 3–4 s.
    let dc = try DriftCorrector(channels: 1)
    let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(dc.outputFormat)!.pointee
    for start in [0.0, 0.5, 3.0, 3.5] {
        let pts = o.host + CMTime(value: CMTimeValue(start * 48_000), timescale: 48_000)
        w.appendAudio(SystemAudioTap.silentBuffer(frames: 24_000, pts: pts, asbd: asbd, format: dc.outputFormat)!, track: "MIC")
    }
    let end = o.host + CMTime(value: 4, timescale: 1)
    let stats = try await w.finish(at: end)
    #expect(stats.failure == nil)
    #expect(stats.audioSilenceFrames["MIC"] == 96_000)
    #expect(w.backlog == 0)
    // Finishing twice (two stop callers) used to raise an Objective-C exception.
    _ = try await w.finish(at: end)

    let asset = AVURLAsset(url: url)
    let audio = try await asset.loadTracks(withMediaType: .audio)
    #expect(audio.count == 1)
    // Without the fill the track is 2.0 s long and everything after the dropout plays 2 s early.
    let range = try await audio[0].load(.timeRange)
    #expect(abs(range.duration.seconds - 4.0) < 0.05)
    let tc = try await asset.loadTracks(withMediaType: .timecode)
    #expect(tc.count == 1)
}

/// What an Apple player shows for the middle pixel of a movie made of `frame`, in sRGB.
private func shown(_ frame: CVPixelBuffer, tenBit: Bool) async throws -> (pixel: [Int], transfer: String?, matrix: String?) {
    let url = tempDir().appendingPathComponent("SCREEN.mov")
    let o = origin(hour: 10)
    var spec = VideoSpec(width: 320, height: 240, fps: 30, bitrate: 10_000_000, tenBit: tenBit)
    spec.codec = .proresLT; spec.sRGB = true
    let w = try VideoFileWriter(url: url, spec: spec, audioTracks: [], origin: o)
    for i in 0..<30 { w.appendVideo(frame, at: o.host + CMTime(value: CMTimeValue(i), timescale: 30)) }
    _ = try await w.finish(at: o.host + CMTime(value: 1, timescale: 1))
    let asset = AVURLAsset(url: url)
    let format = try #require(try await asset.loadTracks(withMediaType: .video).first?.load(.formatDescriptions).first)
    let image = try await AVAssetImageGenerator(asset: asset).image(at: CMTime(value: 1, timescale: 2)).image
    var px = [UInt8](repeating: 0, count: 4)
    let ctx = try #require(CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    ctx.draw(image, in: CGRect(x: -160, y: -120, width: 320, height: 240))
    func ext(_ k: CFString) -> String? { CMFormatDescriptionGetExtension(format, extensionKey: k) as? String }
    return (px[0..<3].map(Int.init), ext(kCMFormatDescriptionExtension_TransferFunction), ext(kCMFormatDescriptionExtension_YCbCrMatrix))
}

/// Screen recordings looked washed out: 128 on the screen played back as 146.
@Test func screenGreysPlayBackAsTheyWere() async throws {
    let frame = grayFrame(320, 240)   // video level 128 = sRGB 130
    // ScreenCaptureKit's own label for 8-bit frames, though they hold sRGB values.
    CVBufferSetAttachment(frame, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2, .shouldPropagate)
    ScreenCapture.label(frame)
    let r = try await shown(frame, tenBit: false)
    #expect(r.transfer == kCMFormatDescriptionTransferFunction_sRGB as String)
    #expect(r.pixel.allSatisfy { abs($0 - 130) <= 3 }, "\(r.pixel)")
}

/// 10-bit screens are captured in RGB: the encoder has to turn that into the matrix the file names.
@Test func tenBitScreenColoursPlayBackAsTheyWere() async throws {
    var pb: CVPixelBuffer?
    CVPixelBufferCreate(nil, 320, 240, kCVPixelFormatType_ARGB2101010LEPacked, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pb)
    let frame = try #require(pb)
    CVPixelBufferLockBaseAddress(frame, [])
    let orange: UInt32 = 3 << 30 | 802 << 20 | 321 << 10 | 160   // 200/80/40 in 10 bits
    let row = CVPixelBufferGetBytesPerRow(frame) / 4, px = CVPixelBufferGetBaseAddress(frame)!.assumingMemoryBound(to: UInt32.self)
    for i in 0..<row * 240 { px[i] = orange }
    CVPixelBufferUnlockBaseAddress(frame, [])
    ScreenCapture.label(frame)
    let r = try await shown(frame, tenBit: true)
    #expect(r.matrix == kCMFormatDescriptionYCbCrMatrix_ITU_R_709_2 as String)
    #expect(zip(r.pixel, [200, 80, 40]).allSatisfy { abs($0 - $1) <= 3 }, "\(r.pixel)")
}

/// A window's rounded corners: see-through, half see-through at the edge, and the colours next to them as they were.
@Test(arguments: [false, true]) func aTransparentWindowStaysTransparent(proRes: Bool) async throws {
    var pb: CVPixelBuffer?
    CVPixelBufferCreate(nil, 320, 240, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pb)
    let frame = try #require(pb)
    CVPixelBufferLockBaseAddress(frame, [])
    let row = CVPixelBufferGetBytesPerRow(frame), px = CVPixelBufferGetBaseAddress(frame)!.assumingMemoryBound(to: UInt8.self)
    // Left to right: nothing, orange at half (premultiplied, as ScreenCaptureKit gives it), orange.
    let columns: [[UInt8]] = [[0, 0, 0, 0], [20, 40, 100, 128], [40, 80, 200, 255]]
    for y in 0..<240 { for x in 0..<320 { for c in 0..<4 { px[y * row + x * 4 + c] = columns[min(2, x / 107)][c] } } }
    CVPixelBufferUnlockBaseAddress(frame, [])
    ScreenCapture.label(frame)

    let url = tempDir().appendingPathComponent("SAFARI.mov"), o = origin(hour: 10)
    var spec = VideoSpec(width: 320, height: 240, fps: 30, bitrate: 10_000_000, tenBit: true)
    spec.sRGB = true; spec.alpha = true; spec.alphaInProRes = proRes
    let w = try VideoFileWriter(url: url, spec: spec, audioTracks: [], origin: o)
    for i in 0..<30 { w.appendVideo(frame, at: o.host + CMTime(value: CMTimeValue(i), timescale: 30)) }
    let stats = try await w.finish(at: o.host + CMTime(value: 1, timescale: 1))
    #expect(stats.failure == nil && stats.framesWritten == 30)

    let image = try await AVAssetImageGenerator(asset: AVURLAsset(url: url)).image(at: CMTime(value: 1, timescale: 2)).image
    var out = [UInt8](repeating: 0, count: 320 * 240 * 4)
    let ctx = try #require(CGContext(data: &out, width: 320, height: 240, bitsPerComponent: 8, bytesPerRow: 1280, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: 320, height: 240))
    for (x, rgba) in [(50, [0, 0, 0, 0]), (160, [100, 40, 20, 128]), (270, [200, 80, 40, 255])] {
        let got = out[(120 * 1280 + x * 4)..<(120 * 1280 + x * 4 + 4)].map(Int.init)
        #expect(zip(got, rgba).allSatisfy { abs($0 - $1) <= 4 }, "\(x): \(got)")
    }
}

/// AVAssetWriter fails for good on a frame that is not later than the one before: one from a flaky camera cost the rest.
@Test func aRepeatedFrameTimeDoesNotEndTheMovie() async throws {
    let url = tempDir().appendingPathComponent("CAM.mov"), o = origin(hour: 10), frame = grayFrame(320, 240)
    var spec = VideoSpec(width: 320, height: 240, fps: 30, bitrate: 1_000_000, tenBit: false)
    spec.codec = .h264
    let w = try VideoFileWriter(url: url, spec: spec, audioTracks: [], origin: o)
    func at(_ i: Int) -> CMTime { o.host + CMTime(value: CMTimeValue(i), timescale: 30) }
    for i in 0..<60 {
        w.appendVideo(frame, at: at(i))
        if i == 30 { w.appendVideo(frame, at: at(i)); w.appendVideo(frame, at: at(i - 3)); w.appendVideo(frame, at: .invalid) }
    }
    let stats = try await w.finish(at: at(60))
    #expect(stats.failure == nil && stats.framesWritten == 60 && stats.framesOutOfOrder == 2 && stats.framesDroppedAtWriter == 0)
    #expect(w.backlog == 0)
    #expect(abs(try await AVURLAsset(url: url).load(.duration).seconds - 2) < 0.05)
}

@Test(arguments: [48_024.0, 47_976.0]) func driftCorrectorKeepsHostTimeAcrossLongGaps(rate: Double) throws {
    let dc = try DriftCorrector(channels: 1)
    let block = [Float](repeating: 0.5, count: 480)
    // Let the fit settle for ten seconds on a device running 500 ppm fast or slow.
    for i in 0..<1_000 {
        _ = dc.process(floatBuffer(block, pts: Double(i * block.count) / rate))
    }
    let resume = Double(1_000 * block.count) / rate + 120
    let first = try #require(dc.process(floatBuffer(block, pts: resume)))
    for i in 1..<100 {
        _ = dc.process(floatBuffer(block, pts: resume + Double(i * block.count) / rate))
    }
    #expect(abs(first.presentationTimeStamp.seconds - resume) < 0.001)
    #expect(dc.stats.discontinuities == 1)
    #expect(dc.stats.droppedFrames == 0)
}

/// The sound output can run at any rate; system audio is recorded at 48 kHz, in tune and in place.
@Test(arguments: [44_100.0, 48_000, 96_000, 24_000, 192_000]) func driftCorrectorConvertsTheRate(rate: Double) throws {
    let dc = try DriftCorrector(sampleRate: 48_000, inputRate: rate, channels: 1)
    let ppm = 40e-6, seconds = 12.0, block = 512
    var asbd = AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
                                           mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
    var fmt: CMAudioFormatDescription?
    CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &fmt)
    var out: [Float] = [], first: Double?
    // 1 kHz on the host clock, from a device that runs 40 ppm slow. Above 48 kHz also 30 kHz, which must not fold into the output.
    for b in 0..<Int(rate * seconds) / block {
        let at = { (i: Int) in Double(b * block + i) / rate * (1 + ppm) }
        let sb = SystemAudioTap.silentBuffer(frames: block, pts: CMTime(seconds: 100 + at(0), preferredTimescale: 1_000_000_000), asbd: asbd, format: try #require(fmt))!
        var p: UnsafeMutablePointer<CChar>?
        CMBlockBufferGetDataPointer(CMSampleBufferGetDataBuffer(sb)!, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: nil, dataPointerOut: &p)
        UnsafeMutableRawPointer(p!).withMemoryRebound(to: Float.self, capacity: block) { f in
            for i in 0..<block { f[i] = Float(0.5 * sin(2 * .pi * 1000 * at(i)) + (rate > 60_000 ? 0.3 * sin(2 * .pi * 30_000 * at(i)) : 0)) }
        }
        guard let o = dc.process(sb) else { continue }
        if first == nil { first = o.presentationTimeStamp.seconds - 100 }
        out += DriftCorrector.floatInterleaved(o, channels: 1)!
    }
    #expect(dc.stats.discontinuities == 0)
    #expect(abs(Double(out.count) / 48_000 - seconds) < 0.05)
    // Sample k is at exactly first + k/48000: compare the last seconds with the tone itself.
    var worst: Float = 0
    for k in (48_000 * 8)..<(48_000 * 11) { worst = max(worst, abs(out[k] - Float(0.5 * sin(2 * .pi * 1000 * (first! + Double(k) / 48_000))))) }
    #expect(worst < 0.01, "off by \(worst)")
}

/// With an audio interface as the output, its inputs come before the tap, and all system audio was lost.
@Test func theTapsBufferIsTheLastOne() {
    let device = AudioBufferList.allocate(maximumBuffers: 3)
    defer { free(device.unsafeMutablePointer) }
    for i in 0..<3 { device[i] = AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(100 + i), mData: nil) }
    func sizes(_ n: Int) -> [UInt32] {
        let l = SystemAudioTap.tapBuffers(device.unsafePointer, count: n)
        defer { free(l.unsafeMutablePointer) }
        return l.map(\.mDataByteSize)
    }
    #expect(sizes(1) == [102] && sizes(2) == [101, 102])
    device.count = 1
    #expect(sizes(1) == [100])
}

@Test func movieWriterRefusesAZeroFrameRate() {
    let url = tempDir().appendingPathComponent("X.mov")
    #expect(throws: (any Error).self) {
        _ = try VideoFileWriter(url: url, spec: VideoSpec(width: 1920, height: 1080, fps: 0, bitrate: 1_000_000, tenBit: false), audioTracks: [], origin: origin(hour: 1))
    }
}

// MARK: - Session lifecycle (a session with no sources opens nothing)

@Test func stoppingBeforeFrameZeroLeavesNoTake() async throws {
    let dir = tempDir().appendingPathComponent("001")
    let s = TakeSession(config: TakeConfig(folder: dir))
    try await s.start(lead: 30)   // a countdown
    #expect(s.isRecording)
    #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("take.json").path))
    do { _ = try await s.stop(); Issue.record("an empty take was saved") } catch SnatchError.cancelled {}
    #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("take.json").path))
    #expect(!s.isRecording && !s.capturing)
}

@Test func stopIsAtomicAndKeepsARatingSavedMidTake() async throws {
    let dir = tempDir().appendingPathComponent("002")
    let s = TakeSession(config: TakeConfig(folder: dir))
    try await s.start()   // the default lead, which is retried if this machine is busy
    while let o = s.origin, HostClock.now() < o.host + CMTime(value: 1, timescale: 10) { try await Task.sleep(for: .milliseconds(20)) }
    try s.addMarker("here")
    // Rated from the Takes list while recording: written straight to take.json.
    var onDisk = try TakeManifest.load(dir)
    #expect(onDisk.status == "recording" && onDisk.markers?.count == 1)
    onDisk.rating = .good; onDisk.note = "keep"
    try onDisk.save(to: dir)

    // Two stops at once (the button and an auto-stop): exactly one does the work.
    async let a: TakeReport? = try? await s.stop()
    async let b: TakeReport? = try? await s.stop()
    let results = await [a, b]
    #expect(results.compactMap { $0 }.count == 1)

    let m = try TakeManifest.load(dir)
    #expect(m.status == "complete")
    #expect((m.durationSeconds ?? 0) > 0.05)
    #expect(m.rating == .good && m.note == "keep" && m.markers?.count == 1)
    #expect(m.pid == nil)
    // And it can start again: a failed or finished take never wedges the session.
    await #expect(throws: (any Error).self) { _ = try await s.stop() }
}

@Test func healthReadingsAreSharedBetweenCallers() async throws {
    let s = TakeSession(config: TakeConfig(folder: tempDir().appendingPathComponent("003")))
    try await s.start()
    try await Task.sleep(for: .milliseconds(600))
    // The window and an MCP get_status asking in the same moment get one reading, from any threads.
    let readings = await withTaskGroup(of: Double.self) { group in
        for _ in 0..<32 { group.addTask { s.health().elapsedSeconds } }
        var all: [Double] = []
        for await r in group { all.append(r) }
        return all
    }
    #expect(Set(readings).count == 1)
    _ = try await s.stop()
}
