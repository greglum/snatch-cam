import Foundation
import Testing
@testable import SnatchCore

// The recorder's life cycle, with sessions that open no devices, and the rules that turn counters into warnings.

/// Every session the controller made, in order.
private final class Sessions: @unchecked Sendable {
    private let lock = NSLock()
    private var made: [TakeSession] = []
    var all: [TakeSession] { lock.withLock { made } }
    /// The ones with their devices open.
    var open: [TakeSession] { all.filter(\.capturing) }
    func make(_ c: TakeConfig) -> TakeSession { let s = TakeSession(config: c, opensDevices: false); lock.withLock { made.append(s) }; return s }
}

/// A controller whose current project records system audio, the one source every Mac has.
private func recorder(_ edit: (inout Scene) -> Void = { $0.add(SourceCatalog.systemAudio()) }) throws -> (SnatchController, Sessions, Library) {
    let lib = try Library(home: tempDir(), root: tempDir())
    let p = try lib.createProject(name: "Test")
    var scene = Scene(); edit(&scene)
    try lib.updateScene(scene, project: p.id)
    let sessions = Sessions()
    return (SnatchController(library: lib, makeSession: { sessions.make($0) }), sessions, lib)
}

private func pastFrameZero(_ started: SnatchController.Started) async throws {
    while let at = started.startsAt, at.timeIntervalSinceNow > -0.1 { try await Task.sleep(for: .milliseconds(20)) }
}

@Test func monitoringOffClosesEveryDevice() async throws {
    let (c, sessions, _) = try recorder()
    try await c.startMonitoring()
    #expect(sessions.open.count == 1 && c.liveSession != nil)
    // The same scene again: nothing is reopened.
    try await c.startMonitoring()
    #expect(sessions.all.count == 1)
    await c.stopMonitoring()
    #expect(sessions.open.isEmpty && c.liveSession == nil)
}

@Test func aTakeWithMonitoringOffOpensAndClosesItsOwnDevices() async throws {
    let (c, sessions, lib) = try recorder()
    try await c.startMonitoring()
    await c.stopMonitoring()
    let started = try await c.start()
    #expect(c.isRecording && sessions.open.count == 1 && sessions.all.count == 2)
    try await pastFrameZero(started)
    let stopped = try await c.stop()
    #expect(stopped.take == started.take && !c.isRecording)
    #expect(sessions.open.isEmpty && c.liveSession == nil)
    #expect(try lib.take(folder: started.folder)?.status == "complete")
}

@Test func recordTakesTheMonitoringCapturesOver() async throws {
    let (c, sessions, _) = try recorder()
    try await c.startMonitoring()
    let started = try await c.start()
    #expect(sessions.all.count == 1, "the devices were reopened")
    await #expect(throws: (any Error).self) { _ = try await c.start() }
    // Turning monitoring off mid-take must not touch the take.
    await c.stopMonitoring()
    #expect(c.isRecording && sessions.open.count == 1)
    try await pastFrameZero(started)
    _ = try await c.stop()
    #expect(sessions.open.isEmpty)
}

@Test func excludedOutputsStayClosedUntilRecorded() async throws {
    let (c, sessions, _) = try recorder { $0.add(SourceCatalog.systemAudio()) }
    let key = try #require(try c.library.currentProject()?.scene.outputs.first?.key)
    try await c.startMonitoring()
    // The only source is excluded: nothing is left to monitor, so everything closes.
    try await c.startMonitoring(excluding: [key])
    #expect(sessions.open.isEmpty && c.liveSession == nil)
    // It is still part of the take.
    let started = try await c.start()
    #expect(started.sources.count == 1 && sessions.open.first?.config.audios.count == 1)
    try await pastFrameZero(started)
    _ = try await c.stop()
    try await c.startMonitoring()
    #expect(sessions.open.count == 1)
    await c.stopMonitoring()
}

@Test func removingOutputsAlsoTakesTheirAudioOutOfMovies() {
    func source(_ k: SourceKind, _ n: String) -> SourceInfo {
        SourceInfo(kind: k, id: n, name: n, detail: "1920×1080 @ 60 Hz", fingerprint: DeviceFingerprint(exactID: n, vendorModel: nil, name: n))
    }
    var s = Scene()
    let cam = s.add(source(.camera, "Cam")).key, mic = s.add(source(.microphone, "Mic")).key
    s.setEmbedded(mic, in: cam, true)
    #expect(s.removing([]).fingerprint == s.fingerprint)
    #expect(s.removing([cam]).outputs.map(\.key) == [mic])
    #expect(s.removing([mic])[cam]?.audio == [])
    #expect(s.outputs.count == 2)
}

@Test func aFailedStartLeavesNoDeviceOpenUnlessMonitoringWantsIt() async throws {
    // A folder that cannot be written makes the take fail after its devices are open.
    func breakTakes(_ c: SnatchController) throws -> () -> Void {
        let takes = try #require(try c.library.currentProject()).takesFolder
        try FileManager.default.createDirectory(at: takes, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: takes.path)
        return { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: takes.path) }
    }
    let (off, offSessions, _) = try recorder()
    let restoreOff = try breakTakes(off); defer { restoreOff() }
    await #expect(throws: (any Error).self) { _ = try await off.start() }
    #expect(offSessions.open.isEmpty && !off.isRecording && off.liveSession == nil)

    let (on, onSessions, _) = try recorder()
    try await on.startMonitoring()
    let restoreOn = try breakTakes(on); defer { restoreOn() }
    await #expect(throws: (any Error).self) { _ = try await on.start() }
    #expect(onSessions.open.count == 1 && !on.isRecording && on.liveSession != nil)
    await on.stopMonitoring()
    #expect(onSessions.open.isEmpty)
}

@Test func stopWaitsForAStartAndSharesItsResult() async throws {
    let (c, _, lib) = try recorder()
    await #expect(throws: (any Error).self) { _ = try await c.stop() }
    let started = try await c.start()
    try await pastFrameZero(started)
    #expect(try await c.stop(ifFolder: "/another/take") == nil)
    #expect(c.isRecording)
    async let a = c.stop(), b = c.stop()
    let both = try await [a, b]
    #expect(both[0].folder == both[1].folder)
    #expect(try lib.takes(project: try #require(try lib.currentProject()).id).count == 1)
    // Stopped in the countdown: no take at all.
    _ = try await c.start(lead: 30)
    do { _ = try await c.stop(); Issue.record("an empty take was saved") } catch SnatchError.cancelled {}
    #expect(try lib.takes(project: try #require(try lib.currentProject()).id).count == 1)
}

@Test func startAndPreviewSayWhatIsMissing() async throws {
    let none = Sessions()
    let empty = SnatchController(library: try Library(home: tempDir(), root: tempDir()), makeSession: { none.make($0) })
    await #expect(throws: (any Error).self) { _ = try await empty.start() }
    let (c, sessions, lib) = try recorder { _ in }
    await #expect(throws: (any Error).self) { _ = try await c.start() }
    #expect(!c.isRecording && sessions.all.isEmpty)
    #expect(try lib.takes(project: try #require(try lib.currentProject()).id).isEmpty)
    await #expect(throws: (any Error).self) { _ = try await c.previewFrame("no such display \(UUID())") }
}

// MARK: - Health

private func texts(_ w: [HealthMonitor.Warning]) -> String { w.map(\.text).joined(separator: "\n") }

@Test func healthRatesComeFromTheIntervalNotTheTotals() {
    let m = HealthMonitor()
    #expect(m.interval(now: 100) == 1)
    #expect(m.interval(now: 102) == 2)
    // Nothing is written before frame zero: that time does not count.
    #expect(m.interval(now: 104, notBefore: 103) == 1)
    #expect(m.interval(now: 104) == 0.001)   // two reads at one moment never divide by zero

    var w: [HealthMonitor.Warning] = []
    var r = HealthMonitor.VideoReading(name: "CAM", isScreen: false, fps: 30, delivered: 300)
    #expect(m.video(r, dt: 1, warn: &w) == nil, "nothing is written while monitoring")
    r.writer = .init(framesWritten: 300)
    _ = m.video(r, dt: 1, warn: &w)
    r.delivered = 360; r.writer?.framesWritten = 358
    let v = m.video(r, dt: 2, warn: &w)
    #expect(v?.deliveredFPS == 30 && v?.writtenFPS == 29)
    #expect(w.isEmpty, "\(texts(w))")
}

@Test func videoWarningsFireOnceForDropsAndOnlyAfterABacklogLasts() {
    let m = HealthMonitor()
    func read(_ r: HealthMonitor.VideoReading) -> [HealthMonitor.Warning] { var w: [HealthMonitor.Warning] = []; _ = m.video(r, dt: 1, warn: &w); return w }
    var r = HealthMonitor.VideoReading(name: "CAM", isScreen: false, fps: 30, delivered: 0, writer: .init())
    #expect(read(r).isEmpty)
    r.writer?.backlog = 16
    #expect(read(r).isEmpty, "one slow second is not a warning")
    #expect(read(r).map(\.key) == ["CAM.backlog"])
    r.writer?.backlog = 0
    #expect(read(r).isEmpty)
    r.captureDropped = 3
    #expect(read(r).map(\.key) == ["CAM.dropped"])
    #expect(read(r).isEmpty, "the same three drops are not news")
    r.writer?.failure = "disk full"
    #expect(texts(read(r)).contains("CAM.mov has stopped being written (disk full)"))
}

@Test func aSilentCameraIsAProblemAndAnIdleScreenIsNot() {
    let m = HealthMonitor()
    func read(_ r: HealthMonitor.VideoReading) -> String { var w: [HealthMonitor.Warning] = []; _ = m.video(r, dt: 1, warn: &w); return texts(w) }
    var cam = HealthMonitor.VideoReading(name: "CAM", isScreen: false, fps: 30, delivered: 0)
    cam.quietSeconds = 2
    #expect(read(cam) == "")
    cam.quietSeconds = 5
    #expect(read(cam).contains("no picture from the camera for 5 s"))
    var screen = HealthMonitor.VideoReading(name: "SCREEN", isScreen: true, fps: 60, delivered: 0)
    screen.quietSeconds = 600
    #expect(read(screen) == "")
    screen.captureFailure = "the display was disconnected"
    #expect(read(screen).contains("frozen from there"))
    screen.captureFailure = nil; screen.poolExhausted = 2
    #expect(read(screen).contains("motion may stutter"))
    #expect(read(screen) == "")
}

@Test func micWarnings() {
    let m = HealthMonitor()
    func read(_ r: HealthMonitor.AudioReading, _ t: Double?) -> [String] { var w: [HealthMonitor.Warning] = []; _ = m.audio(r, takeSeconds: t, warn: &w); return w.map(\.key) }
    var r = HealthMonitor.AudioReading(name: "MIC", isMic: true, levels: AudioLevels(peakDBFS: [-70, -65], clippedSamples: 0), drift: DriftStats())
    #expect(read(r, nil) == [], "monitoring a quiet room is fine")
    #expect(read(r, 9) == [])
    #expect(read(r, 10) == ["MIC.unheard"])
    r.levels = AudioLevels(peakDBFS: [-70, -20], clippedSamples: 0)
    #expect(read(r, 11) == [])
    r.levels = AudioLevels(peakDBFS: [-90], clippedSamples: 0)
    #expect(read(r, 60) == [], "heard once, silence afterwards is normal")
    m.reset()
    #expect(read(r, 60) == ["MIC.unheard"], "a new take starts over")
    r.levels = AudioLevels(peakDBFS: [0], clippedSamples: 12); r.drift?.discontinuities = 1
    #expect(read(r, 61) == ["MIC.clipping", "MIC.dropout"])
    r.levels = AudioLevels(peakDBFS: [-30], clippedSamples: 0); r.quietSeconds = 4
    #expect(read(r, 62) == ["MIC.failed"])
    // System audio is silent whenever nothing plays.
    let system = HealthMonitor.AudioReading(name: "SYSTEM", isMic: false, levels: AudioLevels(peakDBFS: [-120], clippedSamples: 0), quietSeconds: 600)
    #expect(read(system, 600) == [])
}

@Test func hideSelfIdentifiesSnatchCamProcesses() {
    // Bundled app matches by bundle id even when another process (like the CLI) is recording.
    #expect(ScreenCapture.isSelfProcess(100, bundleID: ScreenCapture.appBundleID, selfPID: 200, selfBundleID: ScreenCapture.cliBundleID))
    // Unbundled dev build (`swift run SnatchCam`) has no bundle id and matches by its own PID.
    #expect(ScreenCapture.isSelfProcess(200, bundleID: nil, selfPID: 200, selfBundleID: nil))
    // The CLI itself is never treated as Snatch Cam's UI app.
    #expect(!ScreenCapture.isSelfProcess(200, bundleID: ScreenCapture.cliBundleID, selfPID: 200, selfBundleID: ScreenCapture.cliBundleID))
    // Other apps are never excluded.
    #expect(!ScreenCapture.isSelfProcess(300, bundleID: "com.apple.Safari", selfPID: 200, selfBundleID: ScreenCapture.appBundleID))
}

@Test func hideSelfPersistsAndRestartsMonitoringWhenChanged() async throws {
    let (c, sessions, lib) = try recorder()
    #expect(!lib.hideSelf)
    try await c.startMonitoring()
    #expect(sessions.all.count == 1 && sessions.all.last?.config.hideSelf == false)

    // Turning hideSelf on reopens monitoring with the new filter.
    try lib.setHideSelf(true)
    #expect(lib.hideSelf)
    try await c.startMonitoring()
    #expect(sessions.all.count == 2 && sessions.all.last?.config.hideSelf == true)

    // A take matching the monitor reuses it.
    let started = try await c.start()
    #expect(sessions.all.count == 2 && sessions.open.first?.config.hideSelf == true)
    try await pastFrameZero(started)
    _ = try await c.stop()

    // An explicit per-take override does not reuse a monitor with the opposite setting.
    try await c.startMonitoring()
    #expect(sessions.all.count == 3 && sessions.open.first?.config.hideSelf == true)
    let overridden = try await c.start(hideSelf: false)
    #expect(sessions.all.count == 4 && sessions.open.first?.config.hideSelf == false)
    try await pastFrameZero(overridden)
    _ = try await c.stop()
}
