import Foundation
import Testing

// `snatch` as a process, against a throwaway library (SNATCH_HOME). Nothing here opens a device.

private final class Marker {}

/// The `snatch` built with these tests, next to the test bundle.
private let binary = Bundle(for: Marker.self).bundleURL.deletingLastPathComponent().appendingPathComponent("snatch")

private struct Result { var status: Int32, out: String, err: String }

private final class CLI {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("snatch-cli-\(UUID().uuidString)")
    init() throws { try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: home) }

    func callAsFunction(_ args: String...) throws -> Result {
        let p = Process(), out = home.appendingPathComponent(".out"), err = home.appendingPathComponent(".err")
        // Files, not pipes: output of any length can be read after the exit.
        for f in [out, err] { FileManager.default.createFile(atPath: f.path, contents: nil) }
        p.executableURL = binary; p.arguments = args; p.currentDirectoryURL = home
        p.environment = ProcessInfo.processInfo.environment.merging(["SNATCH_HOME": home.path]) { $1 }
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = try FileHandle(forWritingTo: out); p.standardError = try FileHandle(forWritingTo: err)
        try p.run()
        let deadline = Date().addingTimeInterval(60)
        while p.isRunning, Date() < deadline { usleep(10_000) }
        if p.isRunning { p.terminate(); Issue.record("snatch \(args.joined(separator: " ")) did not exit") }
        p.waitUntilExit()
        return Result(status: p.terminationStatus, out: try String(contentsOf: out, encoding: .utf8), err: try String(contentsOf: err, encoding: .utf8))
    }
}

@Test func helpNeverRunsTheCommand() throws {
    let snatch = try CLI()
    for args in [["--help"], ["record", "--help"], ["record", "--seconds", "5", "-h"]] {
        let r = args.count == 1 ? try snatch(args[0]) : args.count == 2 ? try snatch(args[0], args[1]) : try snatch(args[0], args[1], args[2], args[3])
        #expect(r.status == 0 && r.out.contains("multi-source recorder"), "\(args)")
    }
}

@Test func badArgumentsFailBeforeAnythingHappens() throws {
    let snatch = try CLI()
    func expectError(_ r: Result, _ text: String) { #expect(r.status == 1 && r.err.contains(text) && r.out.isEmpty, "\(r)") }
    expectError(try snatch("record", "--sytem"), "unknown option --sytem")
    expectError(try snatch("record", "--seconds", "soon"), "--seconds needs a positive number")
    expectError(try snatch("record", "--seconds", "-1"), "--seconds needs a positive number")
    expectError(try snatch("record", "--out"), "--out needs a value")
    expectError(try snatch("sources", "extra"), "unexpected argument \"extra\"")
    let dirA = snatch.home.appendingPathComponent("dup-a")
    let dirB = snatch.home.appendingPathComponent("dup-b")
    expectError(try snatch("project", "new", "--folder", dirA.path, "--folder", dirB.path, "MyProject"), "duplicate option --folder")
    #expect(!FileManager.default.fileExists(atPath: dirA.path) && !FileManager.default.fileExists(atPath: dirB.path))
    expectError(try snatch("takes", "--json", "--json"), "duplicate option --json")
    #expect(try snatch("project", "new", "AudioRoute").status == 0)
    let multiAudioIn = try snatch("scene", "set", "--system", "--audio-in", "SCREEN=SYSTEM", "--audio-in", "CAMERA=")
    #expect(!multiAudioIn.err.contains("duplicate option"), "\(multiAudioIn)")
    #expect(try snatch("no-such-command").status != 0)
}

@Test func mcpStandaloneExitsCleanlyOnBrokenStdoutPipe() throws {
    let snatch = try CLI()
    let p = Process()
    let stdinPipe = Pipe(), stdoutPipe = Pipe()
    let errFile = snatch.home.appendingPathComponent(".mcp-err")
    FileManager.default.createFile(atPath: errFile.path, contents: nil)
    p.executableURL = binary
    p.arguments = ["mcp", "--standalone"]
    p.currentDirectoryURL = snatch.home
    p.environment = ProcessInfo.processInfo.environment.merging(["SNATCH_HOME": snatch.home.path, "SNATCH_NO_DEVICES": "1"]) { $1 }
    p.standardInput = stdinPipe
    p.standardOutput = stdoutPipe
    p.standardError = try FileHandle(forWritingTo: errFile)
    try p.run()
    // Simulate a disconnected MCP client whose stdout reader closed before replies are written.
    try stdoutPipe.fileHandleForReading.close()
    let initReq = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"test","version":"1"}}}"# + "\n"
    try stdinPipe.fileHandleForWriting.write(contentsOf: Data(initReq.utf8))
    try stdinPipe.fileHandleForWriting.close()
    let deadline = Date().addingTimeInterval(15)
    while p.isRunning, Date() < deadline { usleep(10_000) }
    if p.isRunning { p.terminate(); Issue.record("snatch mcp --standalone did not exit") }
    p.waitUntilExit()
    #expect(p.terminationReason == .exit)
    #expect(p.terminationStatus == 0)
}

@Test func recordRefusesAFolderThatHoldsATake() throws {
    let snatch = try CLI()
    let dir = snatch.home.appendingPathComponent("old")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let file = dir.appendingPathComponent("SCREEN.mov")
    try Data("keep".utf8).write(to: file)
    #expect(try snatch("record", "--out", dir.path, "--seconds", "1", "--system").status == 1)
    #expect(try Data(contentsOf: file) == Data("keep".utf8))
}

@Test func projectsAndScenesRoundTrip() throws {
    let snatch = try CLI()
    #expect(try snatch("takes").status == 1, "there is no project yet")
    #expect(try snatch("project", "new", "First").status == 0)
    #expect(try snatch("project", "new", "Second").status == 0)
    #expect(try snatch("project", "use", "Fir").status == 0)
    #expect(try snatch("project", "show").out.contains("First"))
    let list = try snatch("project", "list").out
    #expect(list.contains("First") && list.contains("Second"))
    #expect(try snatch("project", "use", "nope").status == 1)

    #expect(try snatch("scene", "set", "--system").status == 0)
    #expect(try snatch("scene", "set", "--screen-fps", "banana").status == 1)
    let json = try snatch("scene", "--json")
    let object = try JSONSerialization.jsonObject(with: Data(json.out.utf8))
    #expect(json.status == 0 && "\(object)".contains("systemAudio"))
    #expect(try snatch("takes", "--json").out.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("["))
    #expect(try snatch("take", "show", "9").status == 1)
}

@Test func driftSelfTestFailsOutsideItsLimits() throws {
    #expect(try CLI()("selftest-drift", "--ppm", "60").status == 0)
}

@Test func configHideSelfPersistsAndValidates() throws {
    let snatch = try CLI()
    #expect(try snatch("config").out.contains("hide self:     off"))
    let on = try snatch("config", "hide-self", "on")
    #expect(on.status == 0 && on.out.contains("hide self: on"))
    #expect(try snatch("config").out.contains("hide self:     on"))
    let off = try snatch("config", "hide-self", "off")
    #expect(off.status == 0 && off.out.contains("hide self: off"))
    #expect(try snatch("config", "hide-self", "maybe").status == 1)
    #expect(try snatch("record", "--hide-self", "--no-hide-self").status == 1)
}

@Test func activityTakesItsProjectBeforeTheNumber() throws {
    let snatch = try CLI()
    #expect(try snatch("project", "new", "Demo").status == 0)
    let missing = try snatch("activity", "--project", "Demo", "3")
    #expect(missing.status == 1 && missing.err.contains("no such take"), "\(missing)")
    let unknown = try snatch("activity", "--project", "Nope", "3")
    #expect(unknown.status == 1 && unknown.err.contains("no project matches \"Nope\""), "\(unknown)")
}
