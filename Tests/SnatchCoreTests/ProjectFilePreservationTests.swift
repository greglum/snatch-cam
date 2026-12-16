import Foundation
import Testing
@testable import SnatchCore

struct ProjectFilePreservationTests {
    @Test func createProjectRefusesToOverwriteUnreadableProjectJSON() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("snatch-proj-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let lib = try Library(home: root, root: root.appendingPathComponent("Projects"))
        let first = try lib.createProject(name: "Existing")

        let foreignDir = root.appendingPathComponent("foreign-project")
        try FileManager.default.createDirectory(at: foreignDir, withIntermediateDirectories: true)
        let originalBytes = Data(#"{"name":"FutureProject","schemaVersion":99,"scene":"incompatible"}"#.utf8)
        let projectFile = foreignDir.appendingPathComponent("project.json")
        try originalBytes.write(to: projectFile)

        #expect(throws: SnatchError.self) {
            _ = try lib.createProject(name: "NewName", folder: foreignDir)
        }
        #expect(try Data(contentsOf: projectFile) == originalBytes)
        #expect(try lib.projects().map(\Project.name) == [first.name])
        #expect(try lib.currentProject()?.id == first.id)
    }
}
