import Foundation
import Testing
@testable import SnatchCore

// Usage statistics: what is counted, and that nothing personal can be in it.

private func listen(_ log: UsageLog) -> Locked<[UsageEvent]> {
    let seen = Locked<[UsageEvent]>([])
    log.send { e in seen.mutate { $0.append(e) } }
    return seen
}

/// A controller recording system audio with no device opened, in a library full of names that must stay here.
private func recorder() throws -> (SnatchController, Library) {
    let lib = try Library(home: tempDir(), root: tempDir())
    let p = try lib.createProject(name: "Secret Launch")
    var scene = Scene(); scene.add(SourceCatalog.systemAudio())
    try lib.updateScene(scene, project: p.id)
    return (SnatchController(library: lib, makeSession: { TakeSession(config: $0, opensDevices: false) }), lib)
}

@Test func aTakeIsCountedFromStartToEnd() async throws {
    let (c, lib) = try recorder()
    let seen = listen(lib.usage)
    let started = try await c.start(by: .agent)
    while let at = started.startsAt, at.timeIntervalSinceNow > -0.1 { try await Task.sleep(for: .milliseconds(20)) }
    _ = try await c.stop()
    let e = seen.value
    #expect(e.map(\.name.text) == ["take.started", "take.start_time", "take.finished", "take.duration"])
    let first = try #require(e.first)
    #expect(first.attributes["by"] == "agent" && first.attributes["system_audio"] == true && first.attributes["cameras"] == 0)
    #expect(e.last?.unit == .seconds && (e.last?.value ?? 0) > 0 && e.last?.attributes["problems"] != nil)
    // Nothing that names the project, its folder, or this Mac.
    for word in ["Secret", "Launch", lib.root.path, NSUserName()] { #expect(!"\(e)".contains(word)) }
}

@Test func takesThatNeverHappenedAreCountedAsThat() async throws {
    let (c, lib) = try recorder()
    let seen = listen(lib.usage)
    _ = try await c.start(lead: 30)
    await #expect(throws: (any Error).self) { _ = try await c.stop() }
    #expect(seen.value.last?.name == "take.cancelled" && !seen.value.contains { $0.name == "take.finished" })
    await #expect(throws: (any Error).self) { _ = try await c.start(projectName: "no such project") }
    #expect(seen.value.last?.name == "take.start_failed" && seen.value.last?.attributes["reason"] == "not_found")
}

@Test func agentCallsAreCountedByToolOnly() async throws {
    let (c, lib) = try recorder()
    let seen = listen(lib.usage)
    let mcp = MCPServer(controller: c)
    func call(_ tool: String, _ args: [String: Any]) async { _ = await mcp.handle(["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": tool, "arguments": args]]) }
    await call("get_status", [:])
    await call("add_marker", ["label": "Jane fluffed it"])
    await call("made_up_by_the_caller", [:])
    #expect(seen.value.map(\.attributes) == [["tool": "get_status", "failed": false], ["tool": "add_marker", "failed": true]])
}

@Test func wordsCannotCarryFreeText() {
    #expect(UsageEvent.Word.provider("apple") == "apple")
    #expect(UsageEvent.Word.provider("https://jane.example/v1") == "other")
    #expect(UsageEvent.Word.version("0.3.0") == "0.3.0")
    for s in ["", "0.3 jane", "/Users/jane", "1.2.3-beta"] { #expect(UsageEvent.Word.version(s) == "unknown") }
    #expect(UsageEvent.Word.reason(SnatchError.capture("Jane\u{2019}s AirPods is in use")) == "capture")
}

@Test func statisticsWaitForTheNoticeAndFollowAnEarlierOptOut() throws {
    let name = "usage-test-\(UUID().uuidString)"
    let d = try #require(UserDefaults(suiteName: name)); defer { d.removePersistentDomain(forName: name) }
    #expect(TelemetryConfig.usageOn(d) && !TelemetryConfig.usageAllowed(d))
    d.set(true, forKey: TelemetryConfig.usageNoticeKey)
    #expect(TelemetryConfig.usageAllowed(d))
    // Reporting was switched off before there were statistics: they stay off, until switched on for themselves.
    d.set(true, forKey: TelemetryConfig.disabledKey)
    #expect(!TelemetryConfig.usageAllowed(d))
    d.set(false, forKey: TelemetryConfig.usageDisabledKey)
    #expect(TelemetryConfig.usageAllowed(d))
}
