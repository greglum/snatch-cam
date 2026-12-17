import Foundation
import Testing
@testable import SnatchCore

private struct BlankSummarizer: Summarizer {
    let name = "blank"
    var reply = ""
    func complete(system: String, user: String) async throws -> String { reply }
}

/// A title service that answers with nothing leaves the take untitled: it must say why, and write no empty summary.
@Test(arguments: ["", "  \n", "\"\""]) func aTitleServiceThatRepliesWithNothingSaysSo(reply: String) async throws {
    let lib = try Library(home: tempDir(), root: tempDir())
    let take = try testTake(lib)
    let pipeline = PostTakePipeline(library: lib)
    pipeline.providers = (FakeTranscriber(), BlankSummarizer(reply: reply))
    _ = try await pipeline.process(take)
    let after = try #require(try lib.take(id: take.id))
    #expect(after.titleError != nil)
    #expect(!FileManager.default.fileExists(atPath: URL(fileURLWithPath: take.folder).appendingPathComponent("summary.md").path))
}
