import Foundation
import Testing
@testable import SnatchCore

struct WindowSelectionTests {
    @Test func windowNoneClearsInsteadOfMatchingSubstringTitle() throws {
        let win1 = SourceInfo(
            kind: .window,
            id: "10",
            name: "Safari - Docs",
            detail: "1200x800",
            fingerprint: DeviceFingerprint(exactID: "10", vendorModel: "Safari", name: "Safari - Docs")
        )
        let win2 = SourceInfo(
            kind: .window,
            id: "11",
            name: "Chrome - Python NoneType error",
            detail: "1200x800",
            fingerprint: DeviceFingerprint(exactID: "11", vendorModel: "Chrome", name: "Chrome - Python NoneType error")
        )
        let mic = SourceInfo(
            kind: .microphone,
            id: "mic-1",
            name: "Volt 1",
            detail: "48 kHz",
            fingerprint: DeviceFingerprint(exactID: "mic-1", vendorModel: "UA", name: "Volt 1")
        )
        let catalog = [win1, win2, mic]

        var scene = Scene()
        try scene.apply(["window": "Docs", "mic": "Volt"], catalog: catalog)
        #expect(scene.outputs(.window).count == 1)
        #expect(scene.outputs(.microphone).count == 1)

        try scene.apply(["window": "none"], catalog: catalog)
        #expect(scene.outputs(.window).isEmpty)
        #expect(scene.outputs(.microphone).count == 1)
    }
}
