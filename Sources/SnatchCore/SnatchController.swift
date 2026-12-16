import AppKit
import CoreGraphics
import Foundation

/// The one object the CLI, MCP server and UI drive: library + at most one running take.
///
/// Record buttons, hot keys, MCP calls, the auto-stop timer and ⌘Q can all arrive at once. `phase` is checked and
/// advanced under `lock` before the first `await` of start and stop, so only one of each proceeds; everything that
/// opens or closes the monitoring captures runs one at a time through `serialized`.
public final class SnatchController: @unchecked Sendable {
    public let library: Library
    private enum Phase { case idle, starting, recording, stopping }
    private var phase = Phase.idle
    /// The take's session, published once its captures are open.
    private var session: TakeSession?
    /// Captures running without a take (previews and meters). Record reuses it when the scene and the devices
    /// it resolved to are unchanged.
    private var monitor: (session: TakeSession, key: Data, project: Int)?
    private var activeTake: (project: Project, number: Int, folder: URL)?
    /// What the running take is made of, in numbers, for the usage statistics of its end.
    private var takeUsage: [String: UsageEvent.Value] = [:]
    /// The stop in progress: a second caller (⌘Q during "Saving…", an auto-stop racing the button) joins it.
    private var stopTask: Task<Stopped, Error>?
    private var monitorTail: Task<Void, Never>?
    private var monitorRequest = 0
    private var monitorForce = false
    /// Someone asked for monitoring and has not turned it off since. While false, nothing keeps a device open between
    /// takes: the captures of a take that failed to start are closed, not kept for previews.
    private var monitorWanted = false
    /// Outputs left closed while monitoring (see `startMonitoring`).
    private var monitorExcluded: Set<String> = []
    private let makeSession: @Sendable (TakeConfig) -> TakeSession
    private var sleepWatcher: SleepWatcher?
    private let lock = NSLock()

    /// Post-take work. Its queue is what `processInBackground` feeds; `pipeline.cancel(folder:)` stops a take.
    public let pipeline: PostTakePipeline

    public convenience init(library: Library) { self.init(library: library, makeSession: { TakeSession(config: $0) }) }

    /// `makeSession`: tests pass sessions that open no devices.
    init(library: Library, makeSession: @escaping @Sendable (TakeConfig) -> TakeSession) {
        self.library = library
        self.makeSession = makeSession
        pipeline = PostTakePipeline(library: library)
        // A forced sleep mid-take (lid closed, Apple menu › Sleep) is marked in the take, in the app and the CLI alike.
        sleepWatcher = SleepWatcher { [weak self] e in self?.lock.withLock { self?.session }?.noteSleep(waking: e == .didWake) }
    }

    /// Transcribes and summarises a finished take in the background (status in TakeRecord.pipeline).
    /// Takes are processed one at a time, in order: a batch re-transcription doesn't upload ten files at once.
    /// Queuing a take that is already queued or running does nothing (two callers can be handed the result of the
    /// same stop and both queue it).
    public func processInBackground(folder: String, provider: String? = nil) {
        // A take whose indexing failed at stop gets another chance here, instead of never being transcribed.
        if (try? library.take(folder: folder)) == nil { _ = try? library.indexTake(at: folder) }
        pipeline.enqueue(folder: folder, provider: provider)
    }

    /// Waits for background post-take work (e.g. before the process exits).
    public func waitForBackgroundWork() async {
        await pipeline.waitForQueue()
    }

    public struct Started: Codable, Sendable {
        public var project: String
        public var take: Int
        public var folder: String
        public var startTimecode: String?
        public var sources: [Scene.Resolution]
        /// Frame zero (wall clock): the files start here, a little after start() returns (or after a countdown).
        public var startsAt: Date?
    }

    public struct Stopped: Codable, Sendable {
        public var project: String
        public var take: Int
        public var folder: String
        public var durationSeconds: Double?
        public var problems: [String]
        public var report: TakeReport
    }

    public struct Status: Codable, Sendable {
        public var recording: Bool
        public var project: String?
        public var take: Int?
        public var folder: String?
        public var health: TakeHealth?
    }

    /// A take is starting, running or being saved.
    public var isRecording: Bool { lock.withLock { phase != .idle } }
    /// Frame zero of the running take (wall clock): nil while idle and while a start is still opening devices.
    public var recordingSince: Date? { lock.withLock { phase == .recording || phase == .stopping ? session : nil }?.originWall }

    /// Scene plus the devices it resolved to (and screen filter options): plugging a device in or toggling hideSelf
    /// changes the key even though the scene did not.
    static func monitorKey(_ scene: Scene, _ config: TakeConfig) -> Data {
        scene.fingerprint + Data((config.sourceKey + (config.hideSelf ? "\nhideSelf" : "")).utf8)
    }

    /// Runs `op` after every earlier one has finished: monitoring restarts, and a take taking the captures over,
    /// never overlap (two sessions opening the same camera, or an older scene finishing last and winning).
    private func serialized<T: Sendable>(_ op: @escaping @Sendable () async throws -> T) async throws -> T {
        let task: Task<T, Error> = lock.withLock {
            let previous = monitorTail
            let t = Task<T, Error> { await previous?.value; return try await op() }
            monitorTail = Task { _ = try? await t.value }
            return t
        }
        return try await task.value
    }

    /// Starts a take in the current project (or `projectName`) using its scene, optionally overridden.
    /// `lead`: seconds from now to frame zero (a countdown); default half a second so every writer is open first.
    /// `by`: who asked, for usage statistics.
    public func start(projectName: String? = nil, scene override: Scene? = nil, lead: Double? = nil, activity: ActivityMode? = nil, hideSelf: Bool? = nil, by: TakeStarter = .app) async throws -> Started {
        try lock.withLock {
            guard phase == .idle else { throw SnatchError.capture(phase == .starting ? "a take is already starting" : "already recording") }
            phase = .starting
        }
        let asked = Date()
        do {
            let started = try await begin(projectName: projectName, scene: override, lead: lead, activity: activity, hideSelf: hideSelf)
            lock.withLock { phase = .recording }
            let config = lock.withLock { session }?.config
            let kinds = (config?.videos.map(\.source.kind) ?? []) + (config?.audios.map(\.source.kind) ?? [])
            let made: [String: UsageEvent.Value] = [
                "by": .word(.init(by)), "countdown": .flag(lead != nil),
                "displays": .int(kinds.count { $0 == .display }), "cameras": .int(kinds.count { $0 == .camera }),
                "mics": .int(kinds.count { $0 == .microphone }), "system_audio": .flag(kinds.contains(.systemAudio)),
            ]
            lock.withLock { takeUsage = made }
            library.usage.count("take.started", 1, made)
            library.usage.measure("take.start_time", Date().timeIntervalSince(asked) * 1000, .milliseconds, made)
            return started
        } catch {
            lock.withLock { phase = .idle; session = nil; activeTake = nil }
            library.usage.count("take.start_failed", 1, ["by": .word(.init(by)), "reason": .word(.reason(error))])
            throw error
        }
    }

    private func begin(projectName: String?, scene override: Scene?, lead: Double?, activity: ActivityMode?, hideSelf: Bool?) async throws -> Started {
        guard let project = try projectName.map({ try library.findProject($0) }) ?? library.currentProject() else {
            throw SnatchError.notFound(projectName.map { "project \"\($0)\"" } ?? "no current project; create one first")
        }
        let scene = override ?? project.scene
        guard !scene.isEmpty else { throw SnatchError.capture("the scene has no sources; set some first") }
        // A sleeping display is missing from the display list: wake displays before matching sources.
        if !scene.screens.isEmpty { await PowerAssertion.wakeDisplays() }
        let (number, folder) = try library.newTakeFolder(in: project)
        do {
            var (config, resolutions) = try scene.makeConfig(folder: folder)
            config.hideSelf = hideSelf ?? library.hideSelf
            guard !config.videos.isEmpty || !config.audios.isEmpty else { throw SnatchError.capture("none of the scene's devices are connected") }
            lock.withLock { activeTake = (project, number, folder) }
            // Reuse the monitoring captures if they are for this exact scene on these exact devices, and all still
            // delivering: recording starts with no device reopen. Anything else is closed first. Queued behind any
            // monitoring restart still opening devices, so that one's captures are the ones taken over or closed.
            let key = Self.monitorKey(scene, config)
            let reused: TakeSession? = try await serialized { [self] in
                guard let m = lock.withLock({ () -> (session: TakeSession, key: Data, project: Int)? in let m = monitor; monitor = nil; return m }) else { return nil }
                if m.key == key, m.project == project.id, m.session.staleSources().isEmpty { return m.session }
                await m.session.stopCaptures()
                return nil
            }
            let s = reused ?? makeSession(config)
            do {
                if reused == nil { try await s.startCaptures() }
                // Published only now: the ticker reads frames and meters from it, and they exist.
                lock.withLock { session = s }
                try await s.beginTake(folder: folder, lead: lead, activity: activity ?? library.activityMode)
            } catch {
                // The take is off; the captures need not be. Healthy ones go back to monitoring (previews stay up),
                // anything else is closed: never a camera left open with nothing holding it, or one that monitoring
                // was told to leave closed.
                _ = try? await serialized { [self] in
                    let keep = lock.withLock { monitor == nil && monitorWanted && (reused != nil || monitorExcluded.isEmpty) }
                    if keep, s.capturing, s.staleSources().isEmpty {
                        lock.withLock { session = nil; monitor = (s, key, project.id) }
                    } else {
                        lock.withLock { session = nil }
                        await s.stopCaptures()
                    }
                }
                throw error
            }
            _ = try? library.indexTake(folder: folder, project: project)
            try? library.setCurrent(project.id)
            return Started(project: project.name, take: number, folder: folder.path,
                           startTimecode: try? TakeManifest.load(folder).startTimecode, sources: resolutions, startsAt: s.originWall)
        } catch {
            // Leave nothing half-made behind: the folder only has a manifest if start got that far.
            if !FileManager.default.fileExists(atPath: folder.appendingPathComponent("take.json").path) {
                try? FileManager.default.removeItem(at: folder)
            }
            throw error
        }
    }

    /// Stops the take and finishes every file. Calls that overlap share one stop and all get its result. Called
    /// while a start is still opening devices, it waits for the start and stops that take. A take stopped before
    /// frame zero leaves nothing behind and throws `SnatchError.cancelled`.
    public func stop() async throws -> Stopped {
        guard let stopped = try await stop(ifFolder: nil) else { throw SnatchError.capture("not recording") }
        return stopped
    }

    /// Stops the take only if it is the one in `folder`; nil when another take (or none) is running. For timers
    /// set for one take: checked and acted on in one step, so a timer can never stop the take after its own.
    public func stop(ifFolder folder: String?) async throws -> Stopped? {
        // A stop must still happen when its caller is cancelled (the stop itself runs in its own task). The pause is
        // in a task of its own too: Task.sleep in a cancelled task returns at once, and this loop would spin.
        while lock.withLock({ phase == .starting }) { await Task.detached { try? await Task.sleep(for: .milliseconds(20)) }.value }
        let task: Task<Stopped, Error>? = try lock.withLock {
            if let folder, activeTake?.folder.path != folder { return nil }
            if phase == .stopping, let t = stopTask { return t }
            guard phase == .recording, let s = session, let take = activeTake else { throw SnatchError.capture("not recording") }
            phase = .stopping
            // Its own task: the stop runs to the end even if the caller that began it is cancelled.
            let t = Task { try await self.finish(s, take) }
            stopTask = t
            return t
        }
        return try await task?.value
    }

    private func finish(_ s: TakeSession, _ take: (project: Project, number: Int, folder: URL)) async throws -> Stopped {
        defer { lock.withLock { phase = .idle; session = nil; activeTake = nil; stopTask = nil } }
        let report: TakeReport
        do { report = try await s.stop() } catch SnatchError.cancelled(let why) {
            if let t = try? library.take(folder: take.folder.path) { _ = try? library.trash(take: t) }
            else { try? FileManager.default.removeItem(at: take.folder) }
            library.usage.count("take.cancelled", 1, lock.withLock { takeUsage })
            throw SnatchError.cancelled(why)
        }
        // The files are safe either way; a take the library could not index is said so, not silently missing from lists.
        var problems = report.problems
        var seconds: Double?
        do { seconds = try library.indexTake(folder: take.folder, project: take.project).durationSeconds } catch {
            seconds = (try? TakeManifest.load(take.folder))?.durationSeconds
            problems.append("The take is saved but could not be added to the library (\(error)); run a rescan")
        }
        var made = lock.withLock { takeUsage }
        made["problems"] = .int(problems.count)
        library.usage.count("take.finished", 1, made)
        if let seconds { library.usage.measure("take.duration", seconds, .seconds, made) }
        return Stopped(project: take.project.name, take: take.number, folder: take.folder.path,
                       durationSeconds: seconds, problems: problems, report: report)
    }

    @discardableResult
    public func addMarker(_ label: String? = nil) throws -> TakeManifest.Marker {
        guard let s = lock.withLock({ phase == .recording ? session : nil }) else { throw SnatchError.capture("not recording") }
        return try s.addMarker(label)
    }

    // MARK: Monitoring

    /// Opens the current project's sources without recording, for previews and meters. Replaces any previous
    /// monitor whose scene or devices differ; `force` reopens even when they match (after the Mac wakes).
    /// Not needed for recording; it only makes Record instant and shows what will be recorded.
    /// `excluding`: keys of outputs whose devices stay closed (their previews are off). Record still records them; it
    /// then opens the devices itself.
    /// Calls may overlap freely: they run one at a time, and only the newest does the work.
    public func startMonitoring(excluding: Set<String> = [], force: Bool = false) async throws {
        let request = lock.withLock { () -> Int in
            monitorRequest += 1
            monitorWanted = true; monitorExcluded = excluding
            if force { monitorForce = true }
            return monitorRequest
        }
        try await serialized { [self] in
            // A newer request is queued behind this one and will read newer state: leave the work to it.
            guard let force = lock.withLock({ () -> Bool? in
                guard monitorRequest == request, phase == .idle else { return nil }
                defer { monitorForce = false }
                return monitorForce
            }) else { return }
            guard let project = try library.currentProject() else { await dropMonitor(); return }
            let scene = project.scene.removing(excluding)
            guard !scene.isEmpty else { await dropMonitor(); return }
            var (config, _) = try scene.makeConfig(folder: project.takesFolder)
            config.hideSelf = library.hideSelf
            let key = Self.monitorKey(scene, config)
            if !force, let m = lock.withLock({ monitor }), m.key == key, m.project == project.id, m.session.staleSources().isEmpty { return }
            await dropMonitor()
            let s = makeSession(config)
            try await s.startCaptures()
            // A take that began meanwhile is queued behind this and takes these captures over (or closes them).
            lock.withLock { monitor = (s, key, project.id) }
        }
    }

    /// Closes every device that monitoring holds (camera light, screen and mic indicators go off) and keeps them closed
    /// between takes until `startMonitoring` is called again. A running take is not touched.
    public func stopMonitoring() async {
        lock.withLock { monitorWanted = false }
        _ = try? await serialized { [self] in await dropMonitor() }
    }

    private func dropMonitor() async {
        guard let m = lock.withLock({ () -> (session: TakeSession, key: Data, project: Int)? in let m = monitor; monitor = nil; return m }) else { return }
        await m.session.stopCaptures()
    }

    /// The session whose captures are live: the recording take, else the monitor.
    public var liveSession: TakeSession? { lock.withLock { session ?? monitor?.session } }

    public func status() -> Status {
        let (s, take, busy) = lock.withLock { (session, activeTake, phase != .idle) }
        return Status(recording: busy, project: take?.project.name ?? (try? library.currentProject())?.name,
                      take: take?.number, folder: take?.folder.path, health: busy ? s?.health() : nil)
    }

    /// The scene output and device that previewFrame shows for `which`.
    static func previewSource(_ which: String, scene: Scene, catalog: [SourceInfo]) throws -> (output: SceneOutput?, source: SourceInfo) {
        let resolved = scene.resolve(catalog: catalog)
        let lower = which.lowercased()
        let output = scene.videos.first { $0.name.lowercased() == lower }
            ?? (["screen", "display"].contains(lower) ? scene.screens.first : nil)
            ?? (lower == "camera" ? scene.outputs(.camera).first : nil)
        var source = output.flatMap { resolved[$0.key]?.source }
        // A scene output whose device is away is not looked up by its name: "SAFARI" would show another Safari window.
        if source == nil, output == nil { source = DeviceMatcher.find(which, kind: .display, in: catalog) ?? DeviceMatcher.find(which, kind: .camera, in: catalog)
            ?? DeviceMatcher.find(which, kind: .window, in: catalog) }
        guard let source else {
            throw SnatchError.notFound(output.map { "not connected: \($0.name) \"\($0.source.name)\"" } ?? "no display, camera or window matches \"\(which)\"")
        }
        return (output, source)
    }

    /// A JPEG of a scene source: an output name ("SCREEN 2", "TALKING HEAD"), "screen"/"display" or "camera" for
    /// the first of that kind, or a device name from list_sources.
    public func previewFrame(_ which: String, maxSide: Int = 1280) async throws -> Data {
        let (output, source) = try Self.previewSource(which, scene: (try? library.currentProject())?.scene ?? Scene(), catalog: SourceCatalog.all())
        // The live capture's frame when this source is being monitored or recorded (no second camera open), whether
        // it was asked for by output name or by device name.
        if let live = liveSession, let name = output?.name ?? live.outputName(forSourceID: source.id), let pb = live.latestFrame(name) {
            return try Preview.jpeg(pixelBuffer: pb, maxSide: maxSide)
        }
        switch source.kind {
        case .display, .window:
            guard let id = UInt32(source.id) else { throw SnatchError.notFound("\(source.kind.rawValue) id") }
            return try await Preview.screen(source.kind == .window ? .window(id) : .display(id, area: output?.area), maxSide: maxSide, excludeSelf: library.hideSelf)
        case .camera:
            return try await Preview.camera(uniqueID: source.id, maxSide: maxSide)
        default: throw SnatchError.capture("\(source.name) has no picture")
        }
    }

    /// Interrupted takes in every project, with their project.
    public func interruptedTakes() -> [(folder: URL, project: Project)] {
        ((try? library.projects()) ?? []).flatMap { p in Recovery.findInterrupted(under: p.takesFolder, depth: 1).map { ($0, p) } }
    }

    /// Finishes interrupted takes in every project and re-indexes them. Run at launch. Failures are reported, not
    /// swallowed: those takes stay interrupted, with the reason in their problems, and are retried next time.
    public func recoverAll() async -> Recovery.Summary {
        let takes = interruptedTakes()
        let projects = Dictionary(takes.map { ($0.folder, $0.project) }, uniquingKeysWith: { a, _ in a })
        let summary = await Recovery.recover(takes.map(\.folder), after: { [library] t in
            if let p = projects[t] { _ = try? library.indexTake(folder: t, project: p) }
        })
        library.usage.count("take.recovered", summary.recovered.count)
        library.usage.count("take.recovery_failed", summary.failed.count)
        return summary
    }
}
