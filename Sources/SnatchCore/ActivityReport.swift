import Foundation

/// A take's screen activity, read back. Agents get it as short lines for the part they ask about: the files themselves
/// are far more than a model should read.
public struct TakeActivity: Sendable {
    public var movies: [ActivityMovie]
    public var events: [ActivityEvent]

    /// nil when the take has none (recorded before this, without a screen, or switched off).
    public static func load(_ folder: URL) -> TakeActivity? {
        guard let d = try? Data(contentsOf: folder.appendingPathComponent(ActivityRecorder.eventsFile)) else { return nil }
        let dec = JSONDecoder()
        var lines = d.split(separator: 0x0A)
        guard !lines.isEmpty, let head = try? dec.decode(ActivityRecorder.Header.self, from: lines.removeFirst()) else { return nil }
        // An interrupted take can end in half a line. Clicks are written when the button comes up, so not quite in order.
        let events = lines.compactMap { try? dec.decode(ActivityEvent.self, from: $0) }
        return TakeActivity(movies: head.movies, events: events.enumerated().sorted { ($0.element.t, $0.offset) < ($1.element.t, $1.offset) }.map(\.element))
    }

    static let maxLines = 300

    /// `movie`: whose pixels the positions are in; nil = the first. `words`: what was said is put between the lines.
    public func report(from: Double = 0, to: Double? = nil, movie: String? = nil, words: [Transcript.Word] = []) throws -> String {
        let wanted = movie.map { $0.lowercased().hasSuffix(".mov") ? String($0.dropLast(4)) : $0 }
        guard let m = wanted == nil ? movies.first : movies.first(where: { $0.name.lowercased() == wanted!.lowercased() }) else {
            throw SnatchError.notFound("screen movie \"\(movie ?? "")\" in this take (\(movies.map(\.name).joined(separator: ", ")))")
        }
        let end = to ?? .infinity
        guard from >= 0, end > from else { throw SnatchError.capture("the range must end after it begins") }
        var lines: [(t: Double, text: String)] = []
        func add(_ t: Double, _ until: Double?, _ text: String) {
            guard t < end, (until ?? t) >= from else { return }
            lines.append((t, (until.map { "\(Self.clock(t))–\($0.isFinite ? Self.clock($0) : "end")" } ?? Self.clock(t)) + "  " + text))
        }

        // Spans: the same picture over several events (another movie's windows moved) is one line.
        var titles: [UInt32: String] = [:], span: (t: Double, text: String, others: String)?, now: ActivityEvent?
        var before = ""
        func picture(_ t: Double) {
            guard let e = now else { return }
            let d = Self.describe(e, in: m.name, titles: titles)
            if let s = span, s.text == d.text, before == d.others { return }
            if let s = span { add(s.t, t, s.text + s.others) }
            // The windows behind seldom change: in full only when they do, and on the first line of the part asked for.
            if t <= from { before = "" }
            span = (t, d.text, d.others.isEmpty ? "" : d.others == before ? " | also as before" : " | also " + d.others)
            before = d.others
        }
        for e in events {
            switch e.type {
            case .windows:
                for w in e.windows ?? [] { if let title = w.title { titles[w.id] = title } }
                now = e
                if let s = e.since { add(s, e.t, "windows moving or resizing") }
                picture(e.t)
            case .title:
                if let id = e.window { titles[id] = e.title }
                picture(e.t)
            case .click, .drag, .scroll:
                guard let at = e.at?[m.name], at.count == 2 else { continue }
                let app = e.app.map { "  \($0)" } ?? "", p = "\(at[0]),\(at[1])"
                switch e.type {
                case .click: add(e.t, nil, (e.button.map { "\($0) " } ?? "") + "click \(p)\(app)")
                case .drag: add(e.t, e.until, "drag \(p)" + (e.to?[m.name].map { " → \($0[0]),\($0[1])" } ?? " → outside") + app)
                default: add(e.t, e.until, "scroll at \(p)\(app)")
                }
            }
        }
        if let s = span { add(s.t, .infinity, s.text + s.others) }
        for phrase in Self.phrases(words) { add(phrase.start, phrase.end, "said: \(phrase.text)") }

        lines = lines.enumerated().sorted { ($0.element.t, $0.offset) < ($1.element.t, $1.offset) }.map(\.element)
        var out = ["\(m.name).mov \(m.width)×\(m.height). Positions are pixels of it from the top left; windows are [x, y, width, height]."]
        let others = movies.filter { $0.name != m.name }.map(\.name)
        if !others.isEmpty { out.append("Also recorded: \(others.joined(separator: ", ")) (ask by name for positions in those).") }
        out += lines.prefix(Self.maxLines).map(\.text)
        if lines.isEmpty { out.append("Nothing in this range.") }
        if lines.count > Self.maxLines { out.append("… \(lines.count - Self.maxLines) more lines, from \(Self.clock(lines[Self.maxLines].t)): ask for a shorter range.") }
        return out.joined(separator: "\n")
    }

    private static func describe(_ e: ActivityEvent, in movie: String, titles: [UInt32: String]) -> (text: String, others: String) {
        if e.locked == true { return ("the Mac is locked", "") }
        func name(_ w: ActivityEvent.Window) -> String {
            w.app + (titles[w.id].map { t in " \"" + (t.count > 60 ? t.prefix(59) + "…" : t) + "\"" } ?? "") + " [\(w.frame[movie]!.map(String.init).joined(separator: ", "))]"
                + (w.covered?[movie].map { $0 < 5 ? "" : " \(($0 + 5) / 10 * 10)% covered" } ?? "")
        }
        let here = (e.windows ?? []).filter { $0.frame[movie]?.count == 4 }
        let front = here.first { $0.id == e.focus }
        func seen(_ w: ActivityEvent.Window) -> Int { w.frame[movie]![2] * w.frame[movie]![3] / 100 * (100 - (w.covered?[movie] ?? 0)) }
        let others = here.filter { $0.id != front?.id }.sorted { seen($0) > seen($1) }
        // Mostly hidden ones by name only: enough to know that something of them shows.
        let clear = others.filter { ($0.covered?[movie] ?? 0) < 75 }.prefix(3), rest = others.filter { o in !clear.contains { $0.id == o.id } }
        var apps: [String] = []
        for w in rest where !apps.contains(w.app) { apps.append(w.app) }
        let list = clear.map(name) + (apps.isEmpty ? [] : ["edges of " + apps.prefix(4).joined(separator: ", ") + (apps.count > 4 ? " and \(apps.count - 4) more" : "")])
        return ((front.map { "focus \(name($0))" } ?? "focus is not in this movie") + (e.moving == true ? " | moving" : ""), list.joined(separator: "; "))
    }

    /// "1:02.5", and back from that or plain seconds.
    static func clock(_ t: Double) -> String {
        let tenths = Int((t * 10).rounded())
        return String(format: "%d:%02d.%d", tenths / 600, tenths / 10 % 60, tenths % 10)
    }
    public static func seconds(_ s: String) -> Double? {
        var total = 0.0
        for part in s.split(separator: ":", omittingEmptySubsequences: false) {
            guard let v = Double(part), v.isFinite, v >= 0 else { return nil }
            total = total * 60 + v
        }
        return total
    }

    static func phrases(_ words: [Transcript.Word]) -> [(start: Double, end: Double, text: String)] {
        var out: [(start: Double, end: Double, text: String)] = [], count = 0
        for w in words {
            if let l = out.last, w.start - l.end <= 0.7, count < 25, !".?!".contains(l.text.last ?? " ") {
                out[out.count - 1] = (l.start, w.end, l.text + " " + w.text); count += 1
            } else { out.append((w.start, w.end, w.text)); count = 1 }
        }
        return out
    }
}

/// Instructions for agents that edit with Snatch Cam's takes. `snatch skill` prints this, so it fits the version installed.
public enum AgentSkill {
    public static let name = "snatch-cam"
    public static let text = """
    ---
    name: snatch-cam
    description: Read and edit takes recorded with Snatch Cam - which window was in front and where, clicks, scrolling, transcript, good and bad attempts, synced files. Use when cropping, zooming, blurring or cutting a Snatch Cam screen recording in DaVinci Resolve or another editor, or when a folder holds take.json.
    ---

    <!-- Made by `snatch skill install`. Run that again after updating Snatch Cam; changes made here are replaced. -->

    # Editing Snatch Cam takes

    A take is a folder. Every file in it starts at the same instant, so second 12.5 is the same moment in all of them, and in
    the transcript and the activity below. The movies and WAVs also carry the same start timecode.

    | File | What |
    |---|---|
    | `SCREEN.mov`, `AREA.mov`, `SAFARI.mov`… | a display, an area of one, or a single window |
    | `TALKING HEAD.mov`, `CAMERA 2.mov`… | cameras |
    | `MIC.wav`, `SYSTEM.wav` | sound, also embedded in the movies it was assigned to |
    | `take.json` | sources, markers, rating, problems |
    | `transcript.json`, `summary.md`, `segments.json` | words with times; title and summary; good, alt, chatter and silence |
    | `activity.jsonl`, `pointer.csv` | what was on the screen. Ask for it as below: don't read these whole |

    ## Asking what was on the screen

    ```sh
    snatch activity 7 --from 0:40 --to 1:10               # take 7 of the current project
    snatch activity 7 --from 0:40 --to 1:10 --transcript  # with what was said in between
    snatch activity "/path/to/take folder" --movie AREA   # any take folder; positions in another movie
    ```

    Over MCP the same is `get_activity`. If `snatch` is not on the PATH, it is
    `/Applications/Snatch Cam.app/Contents/MacOS/snatch`.

    ```
    0:42.1–1:10.4  focus Code "server.ts" [0, 80, 1920, 2400] | also Slack [1900, 200, 1200, 1800] 40% covered; edges of Finder
    0:44.0  click 812,440  Code
    0:51.2–0:53.0  scroll at 900,1200  Code
    ```

    Work in short ranges, a minute or two around the cut. Start with the transcript or segments to choose the moments, then
    ask for the activity there.

    ## Using it

    - **Crop to a window:** positions are pixels of the movie, from its top left. For `[x, y, w, h]` in a W×H movie, hide
      `x` on the left, `y` at the top, `W-x-w` on the right and `H-y-h` at the bottom. Change the crop where the line changes.
    - **Private things:** look at everything after `also` (`as before` means the same list as the line above; `edges of`
      names windows that are mostly hidden). A crop to the focused window removes what is beside it, but an
      always-on-top window can still be over it.
    - **Zoom:** the click is where the attention is. Begin just before it; keep the window's edges inside the picture.
    - **Cuts:** not during a drag, a scroll or while windows are `moving`. Long stretches with no events and no speech can go.
    - **"Click here", "this one":** use `--transcript` and take the click nearest to the words.

    ## What it doesn't know

    - What is inside a window: a panel, a line of code, a web address. Look at one frame for that.
    - Notifications, menus and tooltips, and which way a scroll went. Typing is never recorded.
    - `focus` is the front ordinary window. Before a crop goes into an edit, check one frame of it.
    - Takes without `activity.jsonl` were recorded by an older version, without a screen, or with it switched off.

    """

    /// Writes it to `skills`/snatch-cam/SKILL.md. A file someone else wrote is left alone.
    public static func install(in skills: URL) throws -> URL {
        let file = skills.appendingPathComponent(name).appendingPathComponent("SKILL.md")
        if let old = try? String(contentsOf: file, encoding: .utf8), !old.contains("Made by `snatch skill install`") {
            throw SnatchError.writer("\(file.path) was not made by this command; move it away first")
        }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: file, atomically: true, encoding: .utf8)
        return file
    }
}
