import Foundation

/// A once-a-second picture of a running take: what the health bar, the CLI status line and MCP `get_status` show.
public struct TakeHealth: Codable, Sendable {
    public struct Video: Codable, Sendable {
        public var name: String
        /// Frames the source delivered in the last interval. For a screen this is the *content* rate: low just means
        /// nothing moved, which is fine.
        public var deliveredFPS: Double
        public var writtenFPS: Double
        /// Frames waiting for the encoder right now. Above ~half a second of frames means it is falling behind.
        public var encoderBacklog: Int
        public var encoderStalls: Int
        public var longestStallMs: Int
        public var dropped: Int
    }
    public struct Audio: Codable, Sendable {
        public var name: String
        public var peakDBFS: [Double]
        public var clippedSamples: Int
        public var devicePPM: Double
        public var discontinuities: Int
    }
    public var elapsedSeconds: Double
    public var video: [Video] = []
    public var audio: [Audio] = []
    public var diskFreeBytes: Int64?
    /// At the current total data rate.
    public var diskMinutesLeft: Double?
    public var dataRateMBps: Double = 0
    /// Things to fix now. Empty when all is well.
    public var warnings: [String] = []
}

/// Turns cumulative engine counters into per-interval rates and warnings.
public final class HealthMonitor {
    private var last: [String: Int] = [:]
    private var lastTime: Double?
    /// Counts consecutive intervals a condition held, so one-off blips don't warn.
    private var streak: [String: Int] = [:]

    /// Mics that have peaked at voice level since the last reset.
    private var heard: Set<String> = []

    /// Forgets every baseline: the next read starts fresh (a take beginning on captures that were already running).
    func reset() { last = [:]; lastTime = nil; streak = [:]; heard = [] }

    /// Sets a baseline without reading it, so the next delta counts from here.
    func baseline(_ key: String, _ value: Int) { last[key] = value }

    func delta(_ key: String, _ value: Int) -> Int {
        defer { last[key] = value }
        return value - (last[key] ?? 0)
    }

    /// Seconds since the previous read, never counting time before `notBefore` (the take's t0: nothing is
    /// written before it, so including it would understate rates).
    func interval(now: Double, notBefore: Double? = nil) -> Double {
        defer { lastTime = now }
        guard let last = lastTime else { return 1 }
        return max(0.001, now - max(last, notBefore ?? last))
    }

    /// True once `condition` has held for `n` consecutive reads.
    func sustained(_ key: String, _ condition: Bool, _ n: Int = 2) -> Bool {
        streak[key] = condition ? (streak[key] ?? 0) + 1 : 0
        return streak[key]! >= n
    }

    // MARK: The rules

    /// `key` names the problem, so a message whose number changes is still one problem.
    typealias Warning = (key: String, text: String)

    /// One video output's counters as they stand now (cumulative, except the backlog and the silence).
    struct VideoReading {
        struct Writer {
            var framesWritten = 0, backlog = 0, stalls = 0, longestStallMs = 0, dropped = 0
            var failure: String?
        }
        var name: String
        var isScreen: Bool
        var fps: Double
        var delivered: Int
        var captureDropped = 0
        var poolExhausted = 0
        var captureFailure: String?
        /// Since the source last sent anything.
        var quietSeconds = 0.0
        /// nil while monitoring: nothing is being written.
        var writer: Writer?
    }

    struct AudioReading {
        var name: String
        var isMic: Bool
        var levels: AudioLevels?
        var drift: DriftStats?
        var writerFailure: String?
        var captureFailure: String?
        var quietSeconds = 0.0
    }

    /// Rates of a movie over the last `dt` seconds (nil while nothing is written), and what is wrong with it.
    func video(_ r: VideoReading, dt: Double, warn: inout [Warning]) -> TakeHealth.Video? {
        let name = r.name
        var reading: TakeHealth.Video?
        if let w = r.writer {
            let v = TakeHealth.Video(name: name, deliveredFPS: Double(delta("\(name).delivered", r.delivered)) / dt,
                                     writtenFPS: Double(delta("\(name).written", w.framesWritten)) / dt,
                                     encoderBacklog: w.backlog, encoderStalls: delta("\(name).stalls", w.stalls),
                                     longestStallMs: w.longestStallMs, dropped: w.dropped + r.captureDropped)
            reading = v
            if let why = w.failure {
                warn.append(("\(name).writer", "\(name).mov has stopped being written (\(why)). Stop the take: nothing more of it is being saved."))
            }
            if sustained("\(name).backlog", Double(v.encoderBacklog) > r.fps / 2) {
                warn.append(("\(name).backlog", "\(name): encoder is falling behind (\(v.encoderBacklog) frames queued). Lower resolution, fps or bitrate."))
            }
            if delta("\(name).dropped", v.dropped) > 0 { warn.append(("\(name).dropped", "\(name): \(v.dropped) frames dropped")) }
        }
        if r.isScreen {
            if delta("\(name).pool", r.poolExhausted) > 0 {
                warn.append(("\(name).pool", "\(name): encoder stalled long enough to exhaust the frame buffer; motion may stutter"))
            }
            // An idle screen sends nothing, so silence proves nothing; only the stream ending does.
            if let why = r.captureFailure { warn.append(("\(name).failed", "\(name): \(why). The picture is frozen from there.")) }
        } else if let why = r.captureFailure {
            warn.append(("\(name).failed", "\(name): \(why). No picture is being recorded."))
        } else if r.quietSeconds > 2 {
            warn.append(("\(name).failed", "\(name): no picture from the camera for \(Int(r.quietSeconds)) s. Unplugged, asleep or taken by another app?"))
        }
        return reading
    }

    /// Levels of an audio output, and what is wrong with it. `takeSeconds`: how long the take has run; nil while monitoring.
    func audio(_ r: AudioReading, takeSeconds: Double?, warn: inout [Warning]) -> TakeHealth.Audio? {
        let name = r.name
        var reading: TakeHealth.Audio?
        if let levels = r.levels {
            let a = TakeHealth.Audio(name: name, peakDBFS: levels.peakDBFS, clippedSamples: levels.clippedSamples,
                                     devicePPM: r.drift?.devicePPM ?? 0, discontinuities: r.drift?.discontinuities ?? 0)
            reading = a
            if a.clippedSamples > 0 { warn.append(("\(name).clipping", "\(name): clipping. Turn the gain down.")) }
            if let why = r.writerFailure {
                warn.append(("\(name).writer", "\(name).wav has stopped being written (\(why)). Stop the take: nothing more of it is being saved."))
            }
            if r.isMic {
                if let d = r.drift, delta("\(name).disc", d.discontinuities) > 0 {
                    warn.append(("\(name).dropout", "\(name): audio dropped out (device glitch); the gap was filled with silence"))
                }
                // Quiet stretches are normal; a mic that hasn't picked up anything voice-loud 10 s into the take is not.
                if (a.peakDBFS.max() ?? -120) > -40 { heard.insert(name) }
                if let takeSeconds, takeSeconds >= 10, !heard.contains(name) {
                    warn.append(("\(name).unheard", "\(name): hasn't heard anything since the take started. Wrong mic, muted, or gain down?"))
                }
            }
        }
        if let why = r.captureFailure {
            warn.append(("\(name).failed", r.isMic ? "\(name): \(why). No sound is being recorded from it." : "\(name): \(why)"))
        } else if r.isMic, r.quietSeconds > 2 {
            warn.append(("\(name).failed", "\(name): no sound from the mic for \(Int(r.quietSeconds)) s. Unplugged or taken by another app?"))
        }
        return reading
    }

    static func folderBytes(_ folder: URL) -> Int64 {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(Int64(0)) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    /// The "important usage" figure adds what macOS can purge, but only on the startup disk: for any other volume it is 0,
    /// and every take on an external drive was said to have no time left.
    static func freeBytes(important: Int64?, plain: Int64?) -> Int64? { [important, plain].compactMap { $0 }.max() }

    /// Can take seconds: `DiskGauge` anywhere that must not wait.
    public static func diskFree(_ url: URL) -> Int64? {
        let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        return freeBytes(important: v?.volumeAvailableCapacityForImportantUsage, plain: v?.volumeAvailableCapacity.map(Int64.init))
    }
}
