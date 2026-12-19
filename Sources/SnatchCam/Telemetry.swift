import Foundation
import Sentry
import SnatchCore

/// Crash and error reporting. Builds made with a DSN (scripts/build-app.sh writes it into Info.plist) report to
/// that Sentry project; others report only to Sentry Local (`sentry local serve`, localhost:8969) and nothing
/// leaves the machine. SENTRY_DSN in the environment overrides both. Settings › Privacy switches all of it off.
///
/// Usage statistics go to the same place, under their own switch, and not before the user has seen the notice about
/// them (`UsageNotice`). What can be in them is limited by `UsageEvent`: no names, paths, or anything recorded.
enum Telemetry {
    /// Crash and error reports.
    static var enabled: Bool { !UserDefaults.standard.bool(forKey: TelemetryConfig.disabledKey) }
    static var usageOn: Bool { TelemetryConfig.usageOn(.standard) }
    static var usageAllowed: Bool { TelemetryConfig.usageAllowed(.standard) }
    static var noticeSeen: Bool { UserDefaults.standard.bool(forKey: TelemetryConfig.usageNoticeKey) }
    static var config: TelemetryConfig.Resolved? {
        TelemetryConfig.resolve(env: ProcessInfo.processInfo.environment, builtInDSN: Bundle.main.infoDictionary?["SentryDSN"] as? String, disabled: !enabled && !usageAllowed)
    }

    /// The Settings switches. They take effect at once, both ways.
    static func setEnabled(_ on: Bool) {
        // The statistics switch follows this one until it is set: turning reports off here must not change it unseen.
        let usage = usageOn
        UserDefaults.standard.set(!on, forKey: TelemetryConfig.disabledKey)
        UserDefaults.standard.set(!usage, forKey: TelemetryConfig.usageDisabledKey)
        restart()
    }
    static func setUsage(_ on: Bool) {
        UserDefaults.standard.set(!on, forKey: TelemetryConfig.usageDisabledKey)
        if !on { waiting.mutate { $0 = [] } }
        restart()
    }
    /// The notice was read and closed, with its switch as the user left it.
    static func noticeDone() {
        guard !noticeSeen else { return }
        UserDefaults.standard.set(true, forKey: TelemetryConfig.usageNoticeKey)
        restart()
        let held = waiting.mutate { w in defer { w = [] }; return w }
        if usageAllowed { held.forEach(send) }
    }
    private static func restart() { SentrySDK.close(); start() }

    // MARK: Usage statistics

    /// What happened before the notice was closed: sent after it, or dropped, as the user decides there.
    private static let waiting = Locked<[UsageEvent]>([])

    @Sendable static func record(_ e: UsageEvent) {
        if usageAllowed { send(e) } else if !noticeSeen, usageOn { waiting.mutate { if $0.count < 200 { $0.append(e) } } }
    }

    /// Gives what is buffered a moment to be sent. Waits a second at most: offline, quitting must not hang.
    static func flush() { if config != nil { SentrySDK.flush(timeout: 1) } }

    private static func send(_ e: UsageEvent) {
        let attributes = e.attributes.mapValues { v -> any SentryAttributeValue in
            switch v { case .word(let w): w.text; case .int(let i): i; case .flag(let b): b }
        }
        func options(_ unit: SentryUnit? = nil) -> SentryMetricOptions { SentryMetricOptions(unit: unit, attributes: attributes) }
        switch e.unit {
        case .count: SentrySDK.metrics.count(e.name.text, value: UInt(e.value), options: options())
        case .seconds: SentrySDK.metrics.distribution(e.name.text, value: e.value, options: options(.second))
        case .milliseconds: SentrySDK.metrics.distribution(e.name.text, value: e.value, options: options(.millisecond))
        }
    }

    /// Does nothing when the user has switched reporting off.
    static func start() {
        guard let c = config else { return }
        let env = ProcessInfo.processInfo.environment
        refreshNames()
        SentrySDK.start { o in
            // The SDK stays off without a DSN; the local placeholder points at the local receiver.
            o.dsn = c.dsn
            // Local copies of events for `sentry local serve` (harmless when it isn't running).
            o.enableSpotlight = c.spotlight
            o.spotlightUrl = c.spotlightURL
            let info = Bundle.main.infoDictionary
            o.releaseName = "snatch-cam@" + ((info?["CFBundleShortVersionString"] as? String) ?? "dev") + ((info?["CFBundleVersion"] as? String).map { "+\($0)" } ?? "")
            // Only a downloaded copy on someone's real library counts as a user: not a build from source, not a test run.
            o.environment = !c.hosted ? "local" : Updater.available && env["SNATCH_HOME"] == nil ? "production" : "development"
            o.debug = env["SENTRY_DEBUG"] != nil
            o.sendDefaultPii = false
            o.tracesSampleRate = 0
            // Closing it (the privacy switches) waits this long for unsent reports, on the main thread. Default: 2 s.
            o.shutdownTimeInterval = 0.2
            o.enableAppHangTracking = enabled
            o.enableCrashHandler = enabled
            // Opens, how long they last, and whether they ended in a crash (Sentry's "sessions").
            o.enableAutoSessionTracking = usageAllowed
            // Off: breadcrumbs record the URL (query included) of every provider request, and failed-request
            // capture reports 5xx responses from them, a self-hosted custom endpoint included.
            o.enableNetworkBreadcrumbs = false
            o.enableCaptureFailedRequests = false
            o.enableNetworkTracking = false
            // Everything that is text goes through the scrubber, whoever captured it (this file, the SDK's own
            // integrations, a crash): home paths, device names and keys stay on this Mac.
            o.beforeBreadcrumb = { crumb in
                crumb.message = crumb.message.map { scrub($0) as String }
                for (k, v) in crumb.data ?? [:] { crumb.setData(value: scrub(v) as Any, key: k) }
                return crumb
            }
            o.beforeSend = { event in
                guard enabled else { return nil }
                if event.exceptions?.contains(where: { $0.mechanism?.type == "AppHang" }) == true,
                   !TelemetryConfig.isReportable(hangSinceWake: wokeAt.value.map { Date().timeIntervalSince($0) }) { return nil }
                event.serverName = nil  // the computer's name ("Janes-MacBook-Pro")
                event.user = nil
                if let m = event.message { event.message = SentryMessage(formatted: scrub(m.formatted)) }
                for e in event.exceptions ?? [] { if let v = e.value as String? { e.value = scrub(v) } }
                // Where the app itself is: in a home folder ("/Users/jane/Downloads/Snatch Cam.app") that is a name too.
                // Sentry finds the symbols by the image's ID, not its path.
                for stack in (event.exceptions ?? []).map(\.stacktrace) + (event.threads ?? []).map(\.stacktrace) + [event.stacktrace] {
                    for f in stack?.frames ?? [] { f.package = f.package.map { scrub($0) as String } }
                }
                for image in event.debugMeta ?? [] { image.codeFile = image.codeFile.map { scrub($0) as String } }
                event.extra = event.extra.map { scrub($0 as Any) } as? [String: Any]
                for crumb in event.breadcrumbs ?? [] { crumb.message = crumb.message.map { scrub($0) as String } }
                return event
            }
        }
    }

    // Device names of this Mac, for the scrubber. Only ever added to: an unplugged camera's name is still in the report
    // that says it was unplugged.
    private static let names = Locked<[String: String]>([:])

    /// Called with every device list the app reads.
    static func learnNames(_ devices: [SourceInfo]) {
        names.mutate { for d in devices { $0[d.name] = "[\(d.kind.rawValue)]" } }
    }

    /// Off the main thread: listing devices takes a moment.
    private static func refreshNames() {
        DispatchQueue.global(qos: .utility).async {
            learnNames(SourceCatalog.devices())
            if let host = Host.current().localizedName { names.mutate { $0[host] = "[computer]" } }
        }
    }

    static func scrub(_ s: String) -> String { Redact.personal(s, names: names.value.map { (name: $0.key, placeholder: $0.value) }) }

    /// Something that happened to the Mac, sent only along with an error that follows it. Fixed words, nothing personal.
    static func note(_ what: StaticString) {
        guard enabled else { return }
        let crumb = Breadcrumb(level: .info, category: "mac")
        crumb.message = "\(what)"
        SentrySDK.addBreadcrumb(crumb)
    }

    /// Strings anywhere inside an extras or breadcrumb value.
    static func scrub(_ v: Any) -> Any {
        switch v {
        case let s as String: return scrub(s) as String
        case let a as [Any]: return a.map { scrub($0) as Any }
        case let d as [String: Any]: return d.mapValues { scrub($0) as Any }
        default: return v
        }
    }

    /// The Mac woke: a freeze in the next minute is not reported.
    static func woke() { wokeAt.mutate { $0 = Date() }; note("woke") }
    private static let wokeAt = Locked<Date?>(nil)

    // A modal alert is waiting for the user, not hanging.
    static func modalOpened() { if SentrySDK.isEnabled { SentrySDK.pauseAppHangTracking() } }
    static func modalClosed() { if SentrySDK.isEnabled { SentrySDK.resumeAppHangTracking() } }

    /// An error the user saw in the message bar. Expected ones (a name already taken, a missing key or permission)
    /// are not reported.
    static func capture(_ error: Error, _ context: String) {
        if TelemetryConfig.isExpected(error) { return }
        refreshNames()  // a device plugged in since launch
        // Swift errors otherwise arrive as only "SnatchError 2": send the readable (scrubbed) text as the message.
        let ns = error as NSError
        let text = scrub(Redact.describe(error))
        let event = Event(level: .error)
        event.message = SentryMessage(formatted: text)
        event.tags = ["where": context, "error.type": String(describing: type(of: error)),
                      "error.code": "\(ns.domain) \(ns.code)"]
        event.exceptions = [Exception(value: text, type: String(describing: type(of: error)))]
        SentrySDK.capture(event: event)
    }

    /// A take that was saved with problems: one report for each kind of problem, all with the whole list.
    static func capture(takeProblems problems: [String]) {
        refreshNames()
        let all = problems.map { scrub($0) as String }
        for kind in Set(all.map(TelemetryConfig.kind(problem:))).sorted() {
            SentrySDK.capture(message: "Take saved with a problem: \(kind)") { scope in
                scope.setFingerprint(["take-problem", kind])
                scope.setTag(value: "take", key: "where")
                scope.setExtra(value: all, key: "problems")
            }
        }
    }
}
