import Foundation
import Testing
@testable import SnatchCore

struct MovieRecoveryTests {
    @Test func unreadableMovieStaysRetryable() async throws {
        let fm = FileManager.default
        let dir = tempDir()
        let movie = dir.appendingPathComponent("SCREEN.mov")
        try Data("fragments".utf8).write(to: movie)
        var m = TakeManifest(
            status: "recording",
            startedAt: Date(),
            startTimecode: "",
            originHostSeconds: 0,
            files: [.init(name: "SCREEN.mov", kind: "video")]
        )
        m.pid = 999_999
        try m.save(to: dir)

        // Simulate the movie becoming unreadable/unavailable right before finalizeMovie reads its duration.
        await #expect(throws: (any Error).self) {
            try await Recovery.recover(dir, force: false) { url in
                try fm.removeItem(at: url)
                return try await Recovery.finalizeMovie(url)
            }
        }

        let afterFail = try TakeManifest.load(dir)
        #expect(afterFail.status == "recording")
        #expect(afterFail.report?.problems.contains { $0.hasPrefix(Recovery.failedPrefix) } == true)
        #expect(Recovery.findInterrupted(under: dir) == [dir])

        // Once the file is back, a subsequent recovery pass completes.
        try Data("fragments".utf8).write(to: movie)
        let recovered = try await Recovery.recover(dir, force: false) { _ in 5.0 }
        #expect(recovered.files["SCREEN.mov"] == 5.0)
        #expect(try TakeManifest.load(dir).status == "recovered")
    }

    @Test func emptyMovieStillReportsNothingRecorded() async throws {
        let dir = tempDir()
        let empty = dir.appendingPathComponent("SCREEN.mov")
        try Data().write(to: empty)
        await #expect(throws: Recovery.NothingRecorded.self) {
            try await Recovery.finalizeMovie(empty)
        }
    }
}
