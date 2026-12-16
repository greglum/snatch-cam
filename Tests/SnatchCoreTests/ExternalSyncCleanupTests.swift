import Foundation
import Testing
@testable import SnatchCore

struct ExternalSyncCleanupTests {
    @Test func classifyNeverDeletesOriginalClipMatchingTempPrefix() async throws {
        let dir = tempDir().appendingPathComponent("snatch-cls-originals")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let original = dir.appendingPathComponent("clip.mp4")
        let payload = Data("keep-original-footage".utf8)
        try payload.write(to: original)

        let clip = ExternalMedia.Clip(
            path: original.path,
            name: original.lastPathComponent,
            size: Int64(payload.count),
            start: Date(),
            duration: 1,
            width: nil,
            height: nil,
            proxy: nil
        )
        _ = await ExternalSync.classify(clip, matchedTake: false)

        #expect(FileManager.default.fileExists(atPath: original.path))
        #expect(try Data(contentsOf: original) == payload)
    }
}
