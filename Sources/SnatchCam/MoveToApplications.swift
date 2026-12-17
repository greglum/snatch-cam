import AppKit
import SnatchCore

/// Opened straight from the download's disk image, the app works but can never be updated: the image can't be written
/// to. (In the first day five of 34 people ran into that.) So it offers to put itself in Applications and reopen there.
enum MoveToApplications {
    enum Offer: Equatable {
        /// There is none in Applications.
        case move
        /// An older one is there.
        case replace(version: String)
        /// The same one, or a newer, is there already.
        case open
    }

    /// nil: it runs from somewhere it can be updated. Builds are compared, not versions: 0.3.10 is after 0.3.9.
    static func offer(readOnly: Bool, build: String?, installed: (version: String, build: String)?) -> Offer? {
        guard readOnly else { return nil }
        guard let installed else { return .move }
        return (build ?? "").compare(installed.build, options: .numeric) == .orderedDescending ? .replace(version: installed.version) : .open
    }

    /// Asks, and does it. True when the app in Applications is being opened instead of this one.
    @MainActor static func run() -> Bool {
        let me = Bundle.main.bundleURL, fm = FileManager.default
        // Only a release: a build from source has no updates to miss. (A quarantined app that macOS runs from a hidden,
        // read-only copy, because it was never moved by hand, counts too.)
        guard Updater.available, !CommandLine.arguments.contains("--snapshot"),
              let readOnly = try? me.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly else { return false }
        let folder = ProcessInfo.processInfo.environment["SNATCH_APPLICATIONS"].map { URL(fileURLWithPath: $0) } ?? URL(fileURLWithPath: "/Applications")
        let there = folder.appendingPathComponent("Snatch Cam.app")
        func info(_ app: URL) -> [String: Any]? { NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) as? [String: Any] }
        let installed = info(there).map { ($0["CFBundleShortVersionString"] as? String ?? "?", $0["CFBundleVersion"] as? String ?? "") }
        guard let offer = offer(readOnly: readOnly, build: Bundle.main.infoDictionary?["CFBundleVersion"] as? String, installed: installed) else { return false }

        let a = NSAlert()
        switch offer {
        case .move:
            a.messageText = "Move Snatch Cam to Applications?"
            a.informativeText = "It is running from the download, where it can't be updated. Snatch Cam can move itself and reopen."
            a.addButton(withTitle: "Move and Reopen")
        case .replace(let version):
            a.messageText = "Replace the older Snatch Cam in Applications?"
            a.informativeText = "Version \(version) is there. This newer one is running from the download, where it can't be updated. Your projects and settings stay as they are."
            a.addButton(withTitle: "Replace and Reopen")
        case .open:
            a.messageText = "Snatch Cam is already in Applications"
            a.informativeText = "This one is running from the download, where it can't be updated."
            a.addButton(withTitle: "Open the One in Applications")
        }
        a.addButton(withTitle: "Not Now")
        NSApp.activate()
        guard ask(a) == .alertFirstButtonReturn else { return false }
        let running = NSWorkspace.shared.runningApplications.first { $0.bundleURL?.standardizedFileURL == there.standardizedFileURL }
        if offer == .open, let running {
            running.activate()
            NSApp.terminate(nil)
            return true
        }
        do {
            if offer != .open {
                if running != nil { throw SnatchError.capture("The one in Applications is open. Quit it, then open this one again.") }
                try install(me, at: there, fm)
            }
        } catch {
            let f = NSAlert()
            f.messageText = "Snatch Cam could not be moved"
            f.informativeText = "\(error.localizedDescription)\n\nDrag it onto Applications in the download's window instead, then open it from there."
            _ = ask(f)
            return false
        }
        let c = NSWorkspace.OpenConfiguration()
        c.createsNewApplicationInstance = true   // or macOS would bring this one forward
        // A test run stays with its own library.
        c.environment = ProcessInfo.processInfo.environment.filter { $0.key.hasPrefix("SNATCH_") }
        NSWorkspace.shared.openApplication(at: there, configuration: c) { _, error in
            let problem = error?.localizedDescription
            DispatchQueue.main.async {
                if let problem {
                    let f = NSAlert()
                    f.messageText = "Open Snatch Cam from Applications"
                    f.informativeText = "It is there, but it could not be opened from here: \(problem)"
                    _ = ask(f)
                }
                NSApp.terminate(nil)
            }
        }
        return true
    }

    /// Complete or not at all: copied beside its place first, and what was there goes only once the copy is whole.
    static func install(_ app: URL, at there: URL, _ fm: FileManager = .default) throws {
        let copy = there.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).app")
        defer { try? fm.removeItem(at: copy) }
        try fm.copyItem(at: app, to: copy)
        // The download's mark. Whoever sees this has already been asked by macOS and opened it; with the mark still on,
        // macOS would go on running it from a read-only copy.
        let x = Process()
        x.executableURL = URL(fileURLWithPath: "/usr/bin/xattr"); x.arguments = ["-dr", "com.apple.quarantine", copy.path]
        x.standardError = FileHandle.nullDevice
        try x.run(); x.waitUntilExit()
        if fm.fileExists(atPath: there.path) { _ = try fm.replaceItemAt(there, withItemAt: copy) } else { try fm.moveItem(at: copy, to: there) }
    }

    @MainActor private static func ask(_ a: NSAlert) -> NSApplication.ModalResponse {
        Telemetry.modalOpened(); defer { Telemetry.modalClosed() }   // waiting for an answer, not hanging
        return a.runModal()
    }
}
