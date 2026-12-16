import Foundation
import Testing
@testable import SnatchCore

struct SegmentOverlapTests {
    @Test func nestedModelSegmentsNeverOverlap() {
        let raw = """
        {"segments":[
          {"start":0,"end":20,"kind":"good","label":"Main take","beat":1},
          {"start":2,"end":3,"kind":"alt","label":"Aside"},
          {"start":4,"end":8,"kind":"good","label":"Detail","beat":2}
        ]}
        """
        let parsed = Segmenter.parse(raw)!
        let done = Segmenter.finish(parsed, words: [], total: 30)

        #expect(!done.isEmpty)
        #expect(done.contains { $0.kind != .silence })
        #expect(done.last?.kind == .silence)
        for s in done {
            #expect(s.end > s.start)
        }
        for i in done.indices.dropFirst() {
            #expect(done[i - 1].end <= done[i].start)
        }
    }

    @Test func extendingSegmentSurvivesEarlierSplit() {
        let raw = """
        {"segments":[
          {"start":0,"end":20,"kind":"good","label":"First","beat":1},
          {"start":2,"end":12,"kind":"alt","label":"Overlap"},
          {"start":4,"end":30,"kind":"good","label":"Tail","beat":2}
        ]}
        """
        let parsed = Segmenter.parse(raw)!
        let done = Segmenter.finish(parsed, words: [], total: 30)

        #expect(done.last?.label == "Tail")
        #expect(done.last?.end == 30)
        for s in done {
            #expect(s.end > s.start)
        }
        for i in done.indices.dropFirst() {
            #expect(done[i - 1].end <= done[i].start)
        }
    }
}
