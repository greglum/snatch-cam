import AppKit
import CoreGraphics
import CoreMedia
import Foundation

/// What was on the screen during a take, for an editor (a person's, or an agent's): which window was in front and where,
/// what else was visible, clicks, drags and scrolling, and the pointer. Never what was typed.
///
/// Next to the movies: `activity.jsonl` (first what the movies are, then one event per line, written as it happens, so an
/// interrupted take keeps it) and `pointer.csv` (up to 60 positions a second). Times are seconds from the take's start, and
/// every position is in pixels of the movie it names, from its top left: a crop needs no conversion. What no movie shows is
/// left out.
public enum ActivityMode: String, Codable, Sendable, CaseIterable {
    case on, noTitles = "no-titles", off
}

public struct ActivityMovie: Codable, Sendable, Equatable {
    /// The output's name: "SCREEN" for SCREEN.mov.
    public var name: String
    public var kind: SourceKind
    public var width: Int
    public var height: Int
    /// The display's or window's number, while recording.
    var id: UInt32 = 0
    var area: ScreenArea?
    private enum CodingKeys: String, CodingKey { case name, kind, width, height }

    init(name: String, kind: SourceKind, width: Int, height: Int, id: UInt32, area: ScreenArea? = nil) {
        self.name = name; self.kind = kind; self.width = width; self.height = height; self.id = id; self.area = area
    }
}

/// Where a part of the desktop is in a movie. ScreenCaptureKit scales it evenly to fit: a display centred, a window to the
/// top left (measured on macOS 27).
struct ActivityFrame: Equatable {
    /// In points from the top left of the main display.
    var source: CGRect
    var scale: Double
    var offset: CGPoint
    var size: CGSize

    init?(source: CGRect, width: Int, height: Int, centred: Bool) {
        guard source.width > 0, source.height > 0 else { return nil }
        self.source = source
        size = CGSize(width: width, height: height)
        scale = min(size.width / source.width, size.height / source.height)
        offset = centred ? CGPoint(x: (size.width - source.width * scale) / 2, y: (size.height - source.height * scale) / 2) : .zero
    }

    func point(_ p: CGPoint) -> [Int]? {
        guard source.contains(p) else { return nil }
        return [min(Int(size.width) - 1, Int((p.x - source.minX) * scale + offset.x)), min(Int(size.height) - 1, Int((p.y - source.minY) * scale + offset.y))]
    }

    /// The part of `r` the movie shows: x, y, width, height.
    func rect(_ r: CGRect) -> [Int]? {
        let seen = r.intersection(source)
        guard !seen.isNull, seen.width > 0, seen.height > 0 else { return nil }
        let x = Int(((seen.minX - source.minX) * scale + offset.x).rounded()), y = Int(((seen.minY - source.minY) * scale + offset.y).rounded())
        let right = min(Int(size.width), Int(((seen.maxX - source.minX) * scale + offset.x).rounded())), bottom = min(Int(size.height), Int(((seen.maxY - source.minY) * scale + offset.y).rounded()))
        return right > x && bottom > y ? [x, y, right - x, bottom - y] : nil
    }
}

public struct ActivityEvent: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable { case windows, title, click, drag, scroll }
    public struct Window: Codable, Sendable, Equatable {
        public var id: UInt32
        public var app: String
        public var title: String?
        /// By movie: x, y, width and height of the part inside the picture.
        public var frame: [String: [Int]]
        /// By movie: how many percent of that is behind other windows, when it is more than a little.
        public var covered: [String: Int]?
    }
    public var t: Double
    public var type: Kind
    /// Drags and scrolling: when they ended. `windows`: nil.
    public var until: Double?
    /// `windows`: everything visible, front to back, from `t` until the next such event.
    public var windows: [Window]?
    /// `windows`: the focused one. nil when that is not in any movie.
    public var focus: UInt32?
    /// `windows`: something is being moved or resized; another event follows when it has settled.
    public var moving: Bool?
    /// `windows`: when the move or resize that ends at `t` began. The event before this one holds until then.
    public var since: Double?
    public var locked: Bool?
    /// `title`: the window whose title changed.
    public var window: UInt32?
    public var title: String?
    /// `click`, `drag`, `scroll`: the app under the pointer, and where, by movie.
    public var app: String?
    public var at: [String: [Int]]?
    public var to: [String: [Int]]?
    /// Clicks: "right" for the other button.
    public var button: String?

    init(_ t: Double, _ type: Kind) { self.t = t; self.type = type }
}

/// Turns samples of the windows and the pointer into events. No clock and no system calls of its own, so it can be tested.
struct ActivityTracker {
    struct Window: Equatable { var id: UInt32; var app: String; var title: String; var bounds: CGRect; var normal = true; var opaque = true }
    struct Pointer: Equatable {
        var at: CGPoint
        var left = false, right = false
        /// Running totals, so that a click shorter than the time between two samples still counts.
        var leftDowns: UInt32 = 0, rightDowns: UInt32 = 0, scrolls: UInt32 = 0
    }
    private struct Press { var t: Double; var from: CGPoint; var app: String?; var at: [String: [Int]] }

    let movies: [ActivityMovie]
    let titles: Bool
    private(set) var events: [ActivityEvent] = []
    private var windows: [Window] = []
    private var frames: [String: ActivityFrame] = [:]
    private var shown: ActivityEvent?      // the last `windows` event
    private var pending: (event: ActivityEvent, since: Double, changed: Double)?
    private var titleShown: [UInt32: String] = [:]
    private var titlePending: (id: UInt32, title: String, since: Double)?
    private var last: Pointer?
    private var pressed: [Bool: Press] = [:]     // by "is the right button"
    private var scroll: ActivityEvent?
    private var scrolledAt = 0.0

    static let settle = 0.25, keepUp = 1.0, titleSettle = 1.0, scrollGap = 0.3

    init(movies: [ActivityMovie], titles: Bool) { self.movies = movies; self.titles = titles }

    mutating func takeEvents() -> [ActivityEvent] { defer { events = [] }; return events }

    // MARK: Windows

    /// `list`: front to back.
    mutating func scan(_ list: [Window], frames: [String: ActivityFrame], locked: Bool = false, at t: Double) {
        windows = locked ? [] : list
        self.frames = frames
        var now = ActivityEvent(t, .windows)
        now.windows = visible()
        if locked { now.locked = true }
        // Always-on-top panels are in front of everything without having the focus.
        if let front = windows.indices.first(where: { windows[$0].normal && !isPartOfAnother($0) }).map({ windows[$0] }), now.windows?.contains(where: { $0.id == front.id }) == true { now.focus = front.id }
        place(now, at: t)
        if let f = now.focus, let w = windows.first(where: { $0.id == f }) { retitle(w, at: t) }
    }

    /// Some apps draw menus, popovers and sheets as ordinary windows: untitled, over a larger titled one of the same app.
    /// The focus stays with that one.
    private func isPartOfAnother(_ i: Int) -> Bool {
        let w = windows[i]
        return w.title.isEmpty && windows[(i + 1)...].contains {
            $0.normal && $0.app == w.app && !$0.title.isEmpty && $0.bounds.intersects(w.bounds) && w.bounds.width * w.bounds.height < $0.bounds.width * $0.bounds.height / 2
        }
    }

    private mutating func place(_ now: ActivityEvent, at t: Double) {
        guard let before = shown else { return show(now) }
        if Self.same(before, now) { pending = nil; return }
        // Another window in front is a fact at once. A frame that changes is probably being dragged: wait until it stops.
        if before.focus != now.focus || before.locked != now.locked { return show(now) }
        if let p = pending, Self.same(p.event, now) {
            if t - p.changed >= Self.settle { show(Self.settled(now, p)) }
            return
        }
        let since = pending?.since ?? t
        if t - since >= Self.keepUp { var e = now; e.moving = true; show(e); pending = (now, t, t) } else { pending = (now, since, t) }
    }

    private static func settled(_ e: ActivityEvent, _ p: (event: ActivityEvent, since: Double, changed: Double)) -> ActivityEvent {
        var e = e
        e.t = p.changed
        if p.changed > p.since { e.since = p.since }
        return e
    }

    private mutating func show(_ e: ActivityEvent) {
        events.append(e); shown = e; pending = nil
        for w in e.windows ?? [] { if let title = w.title { titleShown[w.id] = title } }
    }

    /// The same picture: titles have events of their own.
    private static func same(_ a: ActivityEvent, _ b: ActivityEvent) -> Bool {
        func key(_ e: ActivityEvent) -> [ActivityEvent.Window] { (e.windows ?? []).map { var w = $0; w.title = nil; return w } }
        return a.focus == b.focus && a.locked == b.locked && a.moving != true && key(a) == key(b)
    }

    private mutating func retitle(_ w: Window, at t: Double) {
        guard titles, Self.plain(w.title) != Self.plain(titleShown[w.id] ?? ""), !w.title.isEmpty else { titlePending = nil; return }
        guard let p = titlePending, p.id == w.id, Self.plain(p.title) == Self.plain(w.title) else { titlePending = (w.id, w.title, t); return }
        guard t - p.since >= Self.titleSettle else { return }
        var e = ActivityEvent(p.since, .title)
        e.window = w.id; e.title = w.title
        events.append(e); titleShown[w.id] = w.title; titlePending = nil
    }

    /// Without the spinner that terminals put in front of a title, many times a second.
    static func plain(_ title: String) -> Substring { title.drop { !$0.isLetter && !$0.isNumber } }

    private func visible() -> [ActivityEvent.Window] {
        windows.enumerated().compactMap { i, w in
            var out = ActivityEvent.Window(id: w.id, app: w.app, title: titles && !w.title.isEmpty ? w.title : nil, frame: [:])
            for m in movies {
                guard let f = frames[m.name] else { continue }
                if m.kind == .window {   // recorded by itself: nothing covers it, and nothing else is in the picture
                    if m.id == w.id { out.frame[m.name] = f.rect(w.bounds) }
                    continue
                }
                let seen = w.bounds.intersection(f.source)
                guard !seen.isNull, seen.width >= 1, seen.height >= 1, let r = f.rect(w.bounds) else { continue }
                let left = Self.area(of: seen, without: windows[..<i].filter(\.opaque).map(\.bounds)) / (seen.width * seen.height)
                guard left > 0.02 else { continue }
                out.frame[m.name] = r
                if left < 0.98 { out.covered = (out.covered ?? [:]).merging([m.name: Int(((1 - left) * 100).rounded())]) { $1 } }
            }
            return out.frame.isEmpty ? nil : out
        }
    }

    static func area(of r: CGRect, without covers: [CGRect]) -> Double {
        var parts = [r]
        for c in covers {
            parts = parts.flatMap { p -> [CGRect] in
                let x = p.intersection(c)
                guard !x.isNull, x.width > 0, x.height > 0 else { return [p] }
                return [CGRect(x: p.minX, y: p.minY, width: p.width, height: x.minY - p.minY), CGRect(x: p.minX, y: x.maxY, width: p.width, height: p.maxY - x.maxY),
                        CGRect(x: p.minX, y: x.minY, width: x.minX - p.minX, height: x.height), CGRect(x: x.maxX, y: x.minY, width: p.maxX - x.maxX, height: x.height)]
                    .filter { $0.width > 0 && $0.height > 0 }
            }
            if parts.isEmpty { return 0 }
        }
        return parts.reduce(0) { $0 + $1.width * $1.height }
    }

    // MARK: Pointer

    /// Where the pointer is in each movie that shows it.
    func place(_ p: CGPoint) -> (app: String?, at: [String: [Int]]) {
        let under = windows.first { $0.bounds.contains(p) }
        var at: [String: [Int]] = [:]
        for m in movies where m.kind != .window || m.id == under?.id { at[m.name] = frames[m.name]?.point(p) }
        return (under?.app, at)
    }

    mutating func pointer(_ p: Pointer, at t: Double) {
        defer { last = p }
        guard let was = last else { return }
        button(right: false, down: p.left, presses: p.leftDowns &- was.leftDowns, p.at, t)
        button(right: true, down: p.right, presses: p.rightDowns &- was.rightDowns, p.at, t)
        if p.scrolls != was.scrolls {
            if scroll == nil {
                let here = place(p.at)
                if !here.at.isEmpty { var e = ActivityEvent(t, .scroll); e.app = here.app; e.at = here.at; scroll = e }
            }
            scrolledAt = t
        } else if t - scrolledAt >= Self.scrollGap { endScroll() }
    }

    private mutating func endScroll() {
        guard var e = scroll else { return }
        e.until = scrolledAt; events.append(e); scroll = nil
    }

    private mutating func button(right: Bool, down: Bool, presses: UInt32, _ p: CGPoint, _ t: Double) {
        if let press = pressed[right] {
            guard !down else { return }
            pressed[right] = nil
            release(press, right: right, p, t)
        } else if presses > 0 || down {
            let here = place(p), press = Press(t: t, from: p, app: here.app, at: here.at)
            if down { pressed[right] = press } else { release(press, right: right, p, t) }
        }
    }

    private mutating func release(_ press: Press, right: Bool, _ p: CGPoint, _ t: Double) {
        guard !press.at.isEmpty else { return }   // not in any movie
        // A quick click is seldom quite still.
        let dragged = hypot(p.x - press.from.x, p.y - press.from.y) > (t - press.t < 0.25 ? 12 : 4)
        var e = ActivityEvent(press.t, dragged ? .drag : .click)
        e.app = press.app; e.at = press.at
        if right { e.button = "right" }
        if dragged {
            e.until = t
            // The end may be outside the picture, or over another window; then only the start is known.
            e.to = Dictionary(uniqueKeysWithValues: movies.compactMap { m in frames[m.name]?.point(p).map { (m.name, $0) } })
        }
        events.append(e)
    }

    /// The take ends: what is still going on ends with it.
    mutating func finish(at t: Double) {
        if let p = pending { show(Self.settled(p.event, p)) }
        endScroll()
        for (right, press) in pressed { release(press, right: right, last?.at ?? press.from, t) }
        pressed = [:]
    }
}

/// Samples the screen during a take and writes the two files.
final class ActivityRecorder: @unchecked Sendable {
    static let eventsFile = "activity.jsonl", pointerFile = "pointer.csv"
    struct Header: Codable { var version = 1; var movies: [ActivityMovie] }

    private let queue = DispatchQueue(label: "snatch.activity", qos: .userInitiated)
    private let folder: URL, origin: CMTime, movies: [ActivityMovie], excludeSelf: Bool
    private var tracker: ActivityTracker
    private let events: FileHandle, pointer: FileHandle
    private var rows = "", lastRow = "", ticks = 0
    private var timer: DispatchSourceTimer?
    private var _failure: String?
    private let encoder = { let e = JSONEncoder(); e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]; return e }()

    /// Begins at `origin`, which may be a little in the future.
    init(folder: URL, origin: CMTime, movies: [ActivityMovie], titles: Bool, excludeSelf: Bool = false) throws {
        self.folder = folder; self.origin = origin; self.movies = movies; self.excludeSelf = excludeSelf
        tracker = ActivityTracker(movies: movies, titles: titles)
        var first = try encoder.encode(Header(movies: movies)); first.append(0x0A)
        try first.write(to: folder.appendingPathComponent(Self.eventsFile))
        try Data(("t,buttons," + movies.map { "\($0.name) x,\($0.name) y" }.joined(separator: ",") + "\n").utf8).write(to: folder.appendingPathComponent(Self.pointerFile))
        events = try FileHandle(forWritingTo: folder.appendingPathComponent(Self.eventsFile)); try events.seekToEnd()
        pointer = try FileHandle(forWritingTo: folder.appendingPathComponent(Self.pointerFile)); try pointer.seekToEnd()
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + max(0, (origin - HostClock.now()).seconds), repeating: 1.0 / 60, leeway: .milliseconds(3))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    private func tick() {
        let t = max(0, ((HostClock.now() - origin).seconds * 1000).rounded() / 1000)
        if ticks % 6 == 0 {
            let (list, locked) = Self.onScreen(excludeSelf: excludeSelf)
            tracker.scan(list, frames: frames(list), locked: locked, at: t)
        }
        func count(_ e: CGEventType) -> UInt32 { CGEventSource.counterForEventType(.combinedSessionState, eventType: e) }
        func down(_ b: CGMouseButton) -> Bool { CGEventSource.buttonState(.combinedSessionState, button: b) }
        if let at = CGEvent(source: nil)?.location {
            let p = ActivityTracker.Pointer(at: at, left: down(.left), right: down(.right), leftDowns: count(.leftMouseDown), rightDowns: count(.rightMouseDown), scrolls: count(.scrollWheel))
            tracker.pointer(p, at: t)
            let here = tracker.place(at).at
            let row = "\((p.left ? 1 : 0) + (p.right ? 2 : 0))," + movies.map { here[$0.name].map { "\($0[0]),\($0[1])" } ?? "," }.joined(separator: ",")
            if row != lastRow { rows += String(format: "%.3f,", t) + row + "\n"; lastRow = row }
        }
        ticks += 1
        write(pointerToo: ticks % 60 == 0)
    }

    private func write(pointerToo: Bool) {
        do {
            for e in tracker.takeEvents() { var d = try encoder.encode(e); d.append(0x0A); try events.write(contentsOf: d) }
            if pointerToo, !rows.isEmpty { try pointer.write(contentsOf: Data(rows.utf8)); rows = "" }
        } catch {
            // A full disk stops the movies too, and they say so.
            _failure = Redact.describe(error); rows = ""
            timer?.cancel(); timer = nil
        }
    }

    private func frames(_ list: [ActivityTracker.Window]) -> [String: ActivityFrame] {
        var out: [String: ActivityFrame] = [:]
        for m in movies {
            if m.kind == .window {
                out[m.name] = list.first { $0.id == m.id }.flatMap { ActivityFrame(source: $0.bounds, width: m.width, height: m.height, centred: false) }
            } else {
                var r = CGDisplayBounds(m.id)
                if let a = m.area {
                    let k = SourceCatalog.pixelsPerPoint(m.id)
                    r = CGRect(x: r.minX + Double(a.x) / k, y: r.minY + Double(a.y) / k, width: Double(a.width) / k, height: Double(a.height) / k)
                }
                out[m.name] = ActivityFrame(source: r, width: m.width, height: m.height, centred: true)
            }
        }
        return out
    }

    /// Ordinary windows and always-on-top panels, front to back. Not the Dock, the menu bar, menus, or anything too small
    /// to be what someone is showing.
    private static func onScreen(excludeSelf: Bool = false) -> (windows: [ActivityTracker.Window], locked: Bool) {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var locked = false
        let windows = list.compactMap { w -> ActivityTracker.Window? in
            guard let layer = w[kCGWindowLayer as String] as? Int, let id = w[kCGWindowNumber as String] as? UInt32,
                  let b = (w[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }) else { return nil }
            let app = w[kCGWindowOwnerName as String] as? String ?? "App", alpha = w[kCGWindowAlpha as String] as? Double ?? 1
            if app == "loginwindow", layer >= 2000, b.minX >= 0, b.width >= 800, alpha > 0 { locked = true }
            guard (0..<20).contains(layer), alpha > 0, b.width >= 100, b.height >= 80 else { return nil }
            if excludeSelf, let pid = w[kCGWindowOwnerPID as String] as? pid_t,
               ScreenCapture.isSelfProcess(pid, bundleID: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier) { return nil }
            return .init(id: id, app: app, title: (w[kCGWindowName as String] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                         bounds: b, normal: layer == 0, opaque: alpha > 0.9)
        }
        return (windows, locked)
    }

    /// Writes what is left. Returns why the files are incomplete, if they are.
    func finish(at end: CMTime) -> String? {
        queue.sync {
            timer?.cancel(); timer = nil
            if _failure == nil { tracker.finish(at: max(0, ((end - origin).seconds * 1000).rounded() / 1000)); write(pointerToo: true) }
            try? events.close(); try? pointer.close()
            return _failure
        }
    }

    /// The take never started.
    func discard() {
        queue.sync { timer?.cancel(); timer = nil; try? events.close(); try? pointer.close() }
        for f in [Self.eventsFile, Self.pointerFile] { try? FileManager.default.removeItem(at: folder.appendingPathComponent(f)) }
    }
}

extension Library {
    /// Whether takes get `activity.jsonl` and `pointer.csv`.
    public var activityMode: ActivityMode { (try? setting("activity")).flatMap { $0 }.flatMap(ActivityMode.init) ?? .on }
    public func setActivityMode(_ m: ActivityMode) throws { try setSetting("activity", m.rawValue) }
}
