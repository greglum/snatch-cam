import Foundation
import Testing
@testable import SnatchCore

/// System audio runs at the output's rate, not always 48 kHz: its report said 1.8 s for a 2 s gap at 44.1 kHz.
@Test func systemAudioLossIsInSecondsAtAnyRate() throws {
    let dc = try DriftCorrector(sampleRate: 48_000, inputRate: 44_100, channels: 1)
    for i in 0..<800 where !(300..<400).contains(i) && !(500..<600).contains(i) {   // 1 s, twice
        _ = dc.process(floatBuffer(Array(repeating: 0.1, count: 441), pts: 10 + Double(i) * 0.01, rate: 44_100))
    }
    #expect(dc.stats.problem(systemAudio: "SYSTEM") == "SYSTEM: 2.0 s of system audio was missing in 2 places (filled with silence)")
    #expect(DriftStats().problem(systemAudio: "SYSTEM") == nil)
}
