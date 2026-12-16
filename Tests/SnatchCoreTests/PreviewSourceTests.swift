import Foundation
import Testing
@testable import SnatchCore

/// Named like SourceCatalog names them: "App — title", fingerprinted by bundle and window number.
private func window(_ id: String, _ title: String) -> SourceInfo {
    let name = "Safari — \(title)"
    return SourceInfo(kind: .window, id: id, name: name, detail: "1280×800",
                      fingerprint: DeviceFingerprint(exactID: "com.apple.Safari|\(id)", vendorModel: "com.apple.Safari", name: name))
}

@Test func aSceneWindowThatIsGoneIsNotPreviewedAsAnotherWindow() throws {
    var scene = Scene()
    try scene.apply(["window": "Docs"], catalog: [window("10", "Docs")])
    #expect(scene.outputs.map(\.name) == ["SAFARI"])
    // Docs was closed; two other Safari windows are open. SAFARI is the scene's Docs window, not whichever matches its name.
    let open = [window("20", "Bank"), window("21", "Mail")]
    #expect(throws: SnatchError.self) { try SnatchController.previewSource("SAFARI", scene: scene, catalog: open) }
    // A window asked for by its own name is still found.
    #expect(try SnatchController.previewSource("Safari — Bank", scene: scene, catalog: open).source.id == "20")
}
