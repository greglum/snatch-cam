import Foundation
import Testing
@testable import SnatchCore

@Test func transcribeTakesLeavesOutATakeStillBeingRecorded() async throws {
    let home = tempDir()
    let lib = try Library(home: home, root: home.appendingPathComponent("Projects"))
    let p = try lib.createProject(name: "P")
    let (_, folder) = try lib.newTakeFolder(in: p)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var m = TakeManifest(status: "recording", startedAt: Date(), startTimecode: "", originHostSeconds: 0, files: [])
    m.pid = getpid()  // `snatch record` in a terminal, still going
    try m.save(to: folder)
    _ = try lib.indexTake(folder: folder, project: p)
    let c = SnatchController(library: lib, makeSession: { TakeSession(config: $0, opensDevices: false) })
    let reply = await MCPServer(controller: c).handle(["jsonrpc": "2.0", "id": 1, "method": "tools/call",
                                                       "params": ["name": "transcribe_takes", "arguments": ["project": "P"]]])
    let out = (reply?["result"] as? [String: Any])?["structuredContent"] as? [String: Any]
    #expect(out?["queued"] as? [Int] == [])
    await c.waitForBackgroundWork()
}
