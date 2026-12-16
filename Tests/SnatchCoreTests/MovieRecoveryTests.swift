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

    /// What a take leaves that is cut off before its first fragment: sample data of open length, and no index. It can never
    /// be opened, so it must not hold up the take's other files at every launch.
    private static let cutOff: Data = {
        var d = Data([0, 0, 0, 20])
        d += Data("ftypqt  ".utf8)
        d += Data(count: 8)
        d += Data([0, 0, 0, 8])
        d += Data("wide".utf8)
        d += Data([0, 0, 0, 0])
        d += Data("mdat".utf8)
        d += Data(repeating: 7, count: 50_000)
        return d
    }()

    @Test func movieCutOffBeforeItsIndexDoesNotHoldUpTheTake() async throws {
        let dir = tempDir()
        try Self.cutOff.write(to: dir.appendingPathComponent("SCREEN.mov"))
        try Data("fragments".utf8).write(to: dir.appendingPathComponent("CAMERA.mov"))
        var m = TakeManifest(status: "recording", startedAt: Date(), startTimecode: "", originHostSeconds: 0,
                             files: [.init(name: "SCREEN.mov", kind: "video"), .init(name: "CAMERA.mov", kind: "video")])
        m.pid = 999_999
        try m.save(to: dir)
        let r = try await Recovery.recover(dir, force: false) { url in
            url.lastPathComponent == "CAMERA.mov" ? 1.5 : try await Recovery.finalizeMovie(url)
        }
        #expect(r.files == ["CAMERA.mov": 1.5] && r.notes.contains { $0.hasPrefix("SCREEN.mov: nothing was recorded") })
        #expect(try TakeManifest.load(dir).status == "recovered")
    }

    /// With an index something was recorded: a failure to open it is worth another try, never "nothing".
    @Test func damagedMovieWithAnIndexIsTriedAgain() async throws {
        let movie = tempDir().appendingPathComponent("SCREEN.mov")
        var d = Data(Self.cutOff.prefix(28))
        d += Data([0, 0, 0, 16])
        d += Data("moov".utf8)
        d += Data(repeating: 9, count: 8)
        try d.write(to: movie)
        #expect(try Recovery.hasIndex(movie))
        do { _ = try await Recovery.finalizeMovie(movie); Issue.record("opened") } catch { #expect(!(error is Recovery.NothingRecorded)) }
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
