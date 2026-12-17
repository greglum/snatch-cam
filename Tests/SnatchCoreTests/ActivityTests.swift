import CoreGraphics
import CoreMedia
import Foundation
import Testing
@testable import SnatchCore

private typealias Win = ActivityTracker.Window
private let screen = ActivityMovie(name: "SCREEN", kind: .display, width: 2000, height: 1000, id: 1)
private let desk = CGRect(x: 0, y: 0, width: 1000, height: 500)
private func frame(_ m: ActivityMovie, _ r: CGRect) -> [String: ActivityFrame] { [m.name: ActivityFrame(source: r, width: m.width, height: m.height, centred: m.kind != .window)!] }
private func win(_ id: UInt32, _ app: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double, title: String = "", normal: Bool = true) -> Win {
    Win(id: id, app: app, title: title, bounds: CGRect(x: x, y: y, width: w, height: h), normal: normal)
}

/// The numbers ScreenCaptureKit gave for these shapes, in pixels.
@Test func activityPositionsMatchThePicture() throws {
    let wide = try #require(ActivityFrame(source: CGRect(x: 0, y: 0, width: 2056, height: 1329), width: 1920, height: 1080, centred: true))
    #expect(wide.rect(wide.source) == [125, 0, 1670, 1080])   // bars left and right
    let grown = try #require(ActivityFrame(source: CGRect(x: 300, y: 200, width: 900, height: 432), width: 1280, height: 864, centred: false))
    #expect(grown.rect(grown.source) == [0, 0, 1280, 614])   // a window made wider: top left
    let area = try #require(ActivityFrame(source: CGRect(x: 100, y: 50, width: 640, height: 360), width: 1280, height: 720, centred: true))
    #expect(area.point(CGPoint(x: 110, y: 70)) == [20, 40] && area.point(CGPoint(x: 90, y: 70)) == nil)
    #expect(area.rect(CGRect(x: 0, y: 0, width: 200, height: 100)) == [0, 0, 200, 100])   // only what is in the picture
    #expect(area.rect(CGRect(x: 800, y: 0, width: 200, height: 100)) == nil)
}

@Test func activityFollowsFocusAndSettledWindows() {
    var a = ActivityTracker(movies: [screen], titles: true)
    let f = frame(screen, desk)
    let code = win(1, "Code", 0, 0, 500, 500, title: "a.swift"), slack = win(2, "Slack", 400, 0, 600, 500, title: "general")
    a.scan([code, slack], frames: f, at: 0)
    a.scan([code, slack], frames: f, at: 0.1)
    var e = a.takeEvents()
    #expect(e.count == 1 && e[0].focus == 1 && e[0].windows?.map(\.app) == ["Code", "Slack"])
    #expect(e[0].windows?[0].frame == ["SCREEN": [0, 0, 1000, 1000]] && e[0].windows?[0].covered == nil)
    #expect(e[0].windows?[1].frame == ["SCREEN": [800, 0, 1200, 1000]] && e[0].windows?[1].covered == ["SCREEN": 17])
    // Another window in front: at once.
    a.scan([slack, code], frames: f, at: 0.2)
    e = a.takeEvents()
    #expect(e.count == 1 && e[0].t == 0.2 && e[0].focus == 2)
    // Dragged for 1.5 s: once while it moves, then where it stopped, from when it stopped.
    var t = 0.3
    for i in 1...15 { a.scan([win(2, "Slack", 400 - Double(i) * 10, 0, 600, 500), code], frames: f, at: t); t += 0.1 }
    for _ in 0..<5 { a.scan([win(2, "Slack", 250, 0, 600, 500), code], frames: f, at: t); t += 0.1 }
    e = a.takeEvents()
    #expect(e.count == 2 && e[0].moving == true && e[1].moving == nil && abs(e[1].t - 1.7) < 0.01)
    #expect(e.last?.windows?[0].frame == ["SCREEN": [500, 0, 1200, 1000]])
    // A short drag: from when to when.
    a.scan([win(2, "Slack", 260, 0, 600, 500), code], frames: f, at: 4); a.scan([win(2, "Slack", 250, 0, 600, 500), code], frames: f, at: 4.1)
    #expect(a.takeEvents().isEmpty)
    a.scan([win(2, "Slack", 260, 0, 600, 500), code], frames: f, at: 4.2); a.scan([win(2, "Slack", 270, 0, 600, 500), code], frames: f, at: 4.4)
    a.scan([win(2, "Slack", 270, 0, 600, 500), code], frames: f, at: 4.7)
    e = a.takeEvents()
    #expect(e.count == 1 && e[0].t == 4.4 && e[0].since == 4.2)
    // A panel that stays on top covers, but has no focus; a window behind everything is not there; nor is one elsewhere.
    a.scan([win(9, "Panel", 0, 0, 1000, 250, normal: false), win(2, "Slack", 0, 0, 1000, 500), code, win(5, "Mail", 1200, 0, 300, 300)], frames: f, at: 5)
    a.finish(at: 6)
    e = a.takeEvents()
    #expect(e.count == 1 && e[0].focus == 2 && e[0].windows?.map(\.app) == ["Panel", "Slack"] && e[0].windows?[1].covered == ["SCREEN": 50])
    // A menu drawn as a window of its own doesn't take the focus; an untitled window of another app does.
    let edge = win(6, "Edge", 0, 0, 1000, 500, title: "Page")
    a.scan([win(7, "Edge", 100, 100, 160, 80), edge], frames: f, at: 6.2)
    a.scan([win(8, "Player", 100, 100, 160, 80), edge], frames: f, at: 6.4)
    #expect(a.takeEvents().map(\.focus) == [6, 8])
    // In front, but on a display that isn't recorded: not named.
    a.scan([win(5, "Mail", 1200, 0, 300, 300, title: "Private"), code], frames: f, at: 7)
    e = a.takeEvents()
    #expect(e.count == 1 && e[0].focus == nil && e[0].windows?.map(\.app) == ["Code"])
    a.scan([code], frames: f, locked: true, at: 8)
    e = a.takeEvents()
    #expect(e.count == 1 && e[0].locked == true && e[0].windows?.isEmpty == true)
}

@Test func activityTitlesChangeWithoutTheSpinner() {
    let f = frame(screen, desk)
    func run(titles: Bool) -> [ActivityEvent] {
        var a = ActivityTracker(movies: [screen], titles: titles)
        for i in 0..<30 { a.scan([win(1, "Terminal", 0, 0, 500, 500, title: ["⠂ ", "⠐ ", "✳ "][i % 3] + (i < 10 ? "build" : "tests"))], frames: f, at: Double(i) / 10) }
        return a.takeEvents()
    }
    let e = run(titles: true)
    #expect(e.map(\.type) == [.windows, .title] && e.last?.t == 1 && e.last?.title?.hasSuffix("tests") == true)
    let none = run(titles: false)
    #expect(none.count == 1 && none[0].windows?[0].title == nil)
}

@Test func activityClicksDragsAndScrolls() {
    let own = ActivityMovie(name: "CODE", kind: .window, width: 1000, height: 1000, id: 1)
    var a = ActivityTracker(movies: [screen, own], titles: true)
    let f = frame(screen, desk).merging(frame(own, CGRect(x: 0, y: 0, width: 500, height: 500))) { a, _ in a }
    a.scan([win(1, "Code", 0, 0, 500, 500), win(2, "Slack", 400, 0, 600, 500)], frames: f, at: 0)
    _ = a.takeEvents()
    func p(_ x: Double, _ y: Double, down: Bool = false, right: Bool = false, _ l: UInt32 = 100, _ r: UInt32 = 5, _ s: UInt32 = 50) -> ActivityTracker.Pointer {
        .init(at: CGPoint(x: x, y: y), left: down, right: right, leftDowns: l, rightDowns: r, scrolls: s)
    }
    a.pointer(p(10, 10), at: 0)   // what came before the take doesn't count
    #expect(a.takeEvents().isEmpty)
    a.pointer(p(10, 20, 101), at: 1)   // shorter than a sample
    a.pointer(p(800, 20, down: true, 102), at: 2); a.pointer(p(801, 21, 102), at: 2.1)
    a.pointer(p(100, 100, right: true, 102, 6), at: 3); a.pointer(p(100, 100, 102, 6), at: 3.1)
    a.pointer(p(100, 100, down: true, 103, 6), at: 4); a.pointer(p(200, 100, 103, 6), at: 4.5)
    a.pointer(p(1500, 100, 104, 6), at: 5)   // on another display
    a.pointer(p(100, 100, down: true, 105, 6), at: 5.5); a.pointer(p(103, 95, 105, 6), at: 5.6)   // a shaky click
    var e = a.takeEvents()
    #expect(e.map(\.type) == [.click, .click, .click, .drag, .click] && e.map(\.t) == [1, 2, 3, 4, 5.5])
    #expect(e[0].app == "Code" && e[0].at == ["SCREEN": [20, 40], "CODE": [20, 40]])
    #expect(e[1].app == "Slack" && e[1].at == ["SCREEN": [1600, 40]])   // not in the movie of the other window
    #expect(e[2].button == "right" && e[3].until == 4.5 && e[3].to?["SCREEN"] == [400, 200])
    for i in 0..<60 { a.pointer(p(100, 100, 105, 6, 50 + UInt32(min(i, 30))), at: 6 + Double(i) / 60) }
    e = a.takeEvents()
    #expect(e.count == 1 && e[0].type == .scroll && abs((e[0].until ?? 0) - 6.5) < 0.01)
}

@Test func aDragThatEndsOverAnotherWindowHasNoEndInTheMovieOfTheFirst() {
    let own = ActivityMovie(name: "CODE", kind: .window, width: 1000, height: 1000, id: 1)
    var a = ActivityTracker(movies: [screen, own], titles: true)
    let f = frame(screen, desk).merging(frame(own, CGRect(x: 0, y: 0, width: 500, height: 500))) { a, _ in a }
    a.scan([win(2, "Slack", 400, 0, 600, 500), win(1, "Code", 0, 0, 500, 500)], frames: f, at: 0)   // Slack in front, over Code's right edge
    _ = a.takeEvents()
    func p(_ x: Double, _ y: Double, down: Bool = false, _ l: UInt32) -> ActivityTracker.Pointer {
        .init(at: CGPoint(x: x, y: y), left: down, right: false, leftDowns: l, rightDowns: 0, scrolls: 0)
    }
    a.pointer(p(100, 100, 100), at: 0)
    a.pointer(p(100, 100, down: true, 101), at: 1); a.pointer(p(450, 100, 101), at: 1.5)   // ends on Slack, inside Code's bounds
    let e = a.takeEvents()
    #expect(e.count == 1 && e[0].type == .drag && e[0].at?["CODE"] == [200, 200])
    #expect(e[0].to?["SCREEN"] == [900, 200] && e[0].to?["CODE"] == nil)   // Slack covers that spot in CODE.mov
}

@Test func activityIsReadBackAsShortLines() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("activity-\(UUID())")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    #expect(TakeActivity.load(dir) == nil)
    var a = ActivityTracker(movies: [screen], titles: true)
    let f = frame(screen, desk), code = win(1, "Code", 0, 0, 500, 500, title: "a.swift"), slack = win(2, "Slack", 400, 0, 600, 500, title: "general")
    a.scan([code, slack], frames: f, at: 0)
    func p(_ down: Bool, _ n: UInt32) -> ActivityTracker.Pointer { .init(at: CGPoint(x: 10, y: 20), left: down, leftDowns: n) }
    a.pointer(p(false, 0), at: 0); a.pointer(p(true, 1), at: 61)
    a.scan([slack, code], frames: f, at: 61.1)   // written before the click that caused it
    a.pointer(p(false, 1), at: 61.2)
    let enc = JSONEncoder()
    var data = try enc.encode(ActivityRecorder.Header(movies: [screen])) + Data("\n".utf8)
    for e in a.takeEvents() { data += try enc.encode(e) + Data("\n".utf8) }
    data += Data(#"{"t":62,"type":"cli"#.utf8)   // interrupted
    try data.write(to: dir.appendingPathComponent("activity.jsonl"))
    let t = try #require(TakeActivity.load(dir))
    #expect(t.events.map(\.type) == [.windows, .click, .windows])
    let words = [Transcript.Word(text: "click", start: 60.5, end: 60.8), .init(text: "this.", start: 60.9, end: 61.3), .init(text: "Done", start: 70, end: 71)]
    let lines = try t.report(from: 60, to: 65, words: words).split(separator: "\n").map(String.init)
    #expect(lines.dropFirst() == [
        #"0:00.0–1:01.1  focus Code "a.swift" [0, 0, 1000, 1000] | also Slack "general" [800, 0, 1200, 1000] 20% covered"#,
        "1:00.5–1:01.3  said: click this.",
        "1:01.0  click 20,40  Code",
        #"1:01.1–end  focus Slack "general" [800, 0, 1200, 1000] | also Code "a.swift" [0, 0, 1000, 1000] 20% covered"#,
    ])
    #expect(try t.report(movie: "screen.mov") == t.report())
    #expect(throws: SnatchError.self) { try t.report(movie: "CAMERA") }
    #expect(throws: SnatchError.self) { try t.report(from: 5, to: 5) }
    #expect(TakeActivity.seconds("1:30.5") == 90.5 && TakeActivity.seconds("75") == 75 && TakeActivity.seconds("x") == nil && TakeActivity.seconds("") == nil)
}

/// The files of a take that never starts go; a finished one's are closed.
@Test func activityRecorderFilesAndDiscard() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("activity-\(UUID())")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let soon = HostClock.now() + CMTime(seconds: 60, preferredTimescale: 600)
    try ActivityRecorder(folder: dir, origin: soon, movies: [screen], titles: true).discard()
    #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).isEmpty)
    #expect(try ActivityRecorder(folder: dir, origin: soon, movies: [screen], titles: true).finish(at: soon) == nil)
    #expect(TakeActivity.load(dir)?.movies.first?.width == 2000)
}

@Test func theSkillInstallsButNeverOverSomeoneElses() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("skills-\(UUID())")
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = try AgentSkill.install(in: dir)
    #expect(try String(contentsOf: file, encoding: .utf8).hasPrefix("---\nname: snatch-cam\n"))
    _ = try AgentSkill.install(in: dir)   // again, after an update
    try "mine".write(to: file, atomically: true, encoding: .utf8)
    #expect(throws: SnatchError.self) { try AgentSkill.install(in: dir) }
    #expect(try String(contentsOf: file, encoding: .utf8) == "mine")
}
