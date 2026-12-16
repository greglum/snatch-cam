import AppKit
import Observation
import SnatchCore
import Sparkle

/// Checks for new versions and installs them (Sparkle). Only in release builds: scripts/release.sh writes the feed and
/// the public key into Info.plist. A build made from source has neither, and never checks.
///
/// Nothing about an update may touch a take: no check starts and no window opens while recording (it would be in the
/// recording; one that was already open stays), and no relaunch until recording, importing and transcribing are done.
@MainActor @Observable
final class Updater: NSObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    /// This build knows where its updates come from.
    nonisolated static var available: Bool { Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil }
    static var version: String {
        let i = Bundle.main.infoDictionary
        return "\(i?["CFBundleShortVersionString"] as? String ?? "dev") (\(i?["CFBundleVersion"] as? String ?? "source"))"
    }

    @ObservationIgnored private var controller: SPUStandardUpdaterController!
    /// A take is starting, running or being saved.
    @ObservationIgnored private let recording: @MainActor () -> Bool
    /// Anything a relaunch would cut off.
    @ObservationIgnored private let working: @MainActor () -> Bool

    @ObservationIgnored private let usage: UsageLog

    init(usage: UsageLog, recording: @escaping @MainActor () -> Bool, working: @escaping @MainActor () -> Bool) {
        self.usage = usage; self.recording = recording; self.working = working
        super.init()
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
    }

    func check() { controller.updater.checkForUpdates() }

    var checksAutomatically: Bool {
        get { access(keyPath: \.checksAutomatically); return controller.updater.automaticallyChecksForUpdates }
        set { withMutation(keyPath: \.checksAutomatically) { controller.updater.automaticallyChecksForUpdates = newValue } }
    }
    var installsAutomatically: Bool {
        get { access(keyPath: \.installsAutomatically); return controller.updater.automaticallyDownloadsUpdates }
        set { withMutation(keyPath: \.installsAutomatically) { controller.updater.automaticallyDownloadsUpdates = newValue } }
    }

    // MARK: Sparkle asks

    nonisolated func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
        guard MainActor.assumeIsolated({ recording() }) else { return }
        throw NSError(domain: "SnatchCam.Updater", code: 1, userInfo: [NSLocalizedDescriptionKey: "Stop recording first, then check for updates."])
    }

    /// A scheduled check that began before the take and found something during it: not shown. The next check finds it again.
    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        !MainActor.assumeIsolated { recording() }
    }
    /// An alert waits for an answer with the main queue held: the hang detector would report that as a frozen app.
    nonisolated func standardUserDriverWillShowModalAlert() { MainActor.assumeIsolated { Telemetry.modalOpened() } }
    nonisolated func standardUserDriverDidShowModalAlert() { MainActor.assumeIsolated { Telemetry.modalClosed() } }
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) { MainActor.assumeIsolated { usage.count("update.found") } }
    nonisolated func updater(_ updater: SPUUpdater, willInstallUpdate item: SUAppcastItem) { MainActor.assumeIsolated { usage.count("update.installing") } }
    nonisolated func updater(_ updater: SPUUpdater, didAbortWithError error: any Error) {
        let e = error as NSError
        // "You're up to date" and the refusal during a take arrive here too.
        guard e.domain == SUSparkleErrorDomain, e.code != Int(SUError.noUpdateError.rawValue) else { return }
        MainActor.assumeIsolated { usage.count("update.failed", 1, ["code": .int(e.code)]) }
    }

    /// "Install and Relaunch" while something is running: installs as soon as it has finished.
    nonisolated func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem, untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        MainActor.assumeIsolated {
            guard working() else { return false }
            let install = Unchecked(installHandler)
            Task { @MainActor in
                while working() { try? await Task.sleep(for: .seconds(1)) }
                install.value()
            }
            return true
        }
    }
}
