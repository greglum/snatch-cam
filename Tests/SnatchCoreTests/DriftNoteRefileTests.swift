import Foundation
import Testing
@testable import SnatchCore

/// A clip filed again under another shot type: its old copy goes, and so does the clock-drift note about that copy.
@Test func aClipFiledAgainTakesItsDriftNoteAlong() async throws {
    let fm = FileManager.default
    let lib = try Library(home: tempDir(), root: tempDir())
    let p = try lib.createProject(name: "P")
    let volume = tempDir()
    let file = volume.appendingPathComponent("DCIM/100MEDIA/C0001.MP4")
    try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("clip".utf8).write(to: file)
    let c = ExternalMedia.Clip(path: file.path, name: "C0001.MP4", size: 4)
    let card = ExternalMedia.Card(volume: volume, volumeName: "Untitled", volumeUUID: "A", camera: "Camera", clips: [c])
    let (_, folder) = try lib.newTakeFolder(in: p)
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    try TakeManifest(status: "complete", startedAt: Date(), startTimecode: "", originHostSeconds: 0, durationSeconds: 600, files: []).save(to: folder)
    var s = ExternalMedia.Suggestion(clip: c, imported: false)
    s.take = try lib.indexTake(folder: folder, project: p)
    _ = try await ExternalMedia.importClip(s, shot: .angle, card: card, project: p, library: lib, progress: nil)
    // What lining up a drifting camera by its audio leaves on the take.
    let note = try #require(ExternalMedia.driftWarning(clip: "external/Camera/angle/C0001.MP4", drift: 80e-6, overlap: 600))
    try TakeManifest.update(folder) { m in var r = m.report ?? TakeReport(); r.problems.append(note); m.report = r }
    _ = try lib.indexTake(folder: folder, project: p)
    _ = try await ExternalMedia.importClip(s, shot: .talkingHead, card: card, project: p, library: lib, progress: nil)
    let m = try TakeManifest.load(folder)
    #expect(m.files.map(\.name) == ["external/Camera/talking-head/C0001.MP4"])
    #expect(m.report?.problems.contains { $0.hasPrefix("external/Camera/angle/C0001.MP4: ") } == false)
    #expect(try lib.take(folder: folder.path)?.problems == 0)
}
