import Foundation
import Testing
@testable import SnatchCore

private func titledTake(_ lib: Library, _ p: Project, said: String, title: String) throws -> Int {
    let (_, folder) = try lib.newTakeFolder(in: p)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try TakeManifest(status: "complete", startedAt: Date(), startTimecode: "", originHostSeconds: 0, files: []).save(to: folder)
    let t = try lib.indexTake(folder: folder, project: p)
    try lib.saveTranscript(Transcript(provider: "test", source: "MIC.wav", text: said, words: []),
                           summary: SummaryPrompt.markdown(fromReply: title), take: t.id)
    return t.id
}

@Test func searchingForTitleDoesNotFindEveryTitledTake() throws {
    let home = tempDir()
    let lib = try Library(home: home, root: home.appendingPathComponent("Projects"))
    let p = try lib.createProject(name: "P")
    let flexbox = try titledTake(lib, p, said: "Flexbox puts the boxes in a row.", title: "Flexbox layouts")
    let head = try titledTake(lib, p, said: "The title tag goes in the head.", title: "Head elements")
    #expect(try lib.search("title").map(\.id) == [head])
    #expect(try lib.search("titles").map(\.id) == [head])
    #expect(try lib.search("layouts").map(\.id) == [flexbox])
}

@Test func anOlderIndexLosesTheTitleHeading() throws {
    let home = tempDir()
    let lib = try Library(home: home, root: home.appendingPathComponent("Projects"))
    let p = try lib.createProject(name: "P")
    let id = try titledTake(lib, p, said: "Flexbox puts the boxes in a row.", title: "Flexbox layouts")
    // As builds before migration 5 indexed it.
    try lib.db.run("UPDATE transcripts_fts SET summary = ? WHERE take_id = ?", ["## Title\nFlexbox layouts\n", id])
    try lib.db.exec("PRAGMA user_version = 4")
    try Library.migrate(lib.db)
    #expect(try lib.search("title").isEmpty)
    #expect(try lib.search("layouts").map(\.id) == [id])
}
