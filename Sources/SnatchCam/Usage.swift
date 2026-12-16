import AppKit
import SnatchCore
import SwiftUI

/// A part of the app someone used.
enum Feature: String, CaseIterable {
    case marker, stopAsBad = "stop_as_bad", rateGood = "rate_good", rateBad = "rate_bad", rateClear = "rate_clear", trash
    case projectCreate = "project_create", projectSwitch = "project_switch", projectFolder = "project_folder"
    case sourceArm = "source_arm", sourceDisarm = "source_disarm", sourceHide = "source_hide", sourceSettings = "source_settings"
    case monitoringOn = "monitoring_on", monitoringOff = "monitoring_off", previewOn = "preview_on", previewOff = "preview_off", overlay
    case takes, search, transcribe, transcribeCancel = "transcribe_cancel", settings, permissions
}

extension AppModel {
    func used(_ f: Feature, _ attributes: [String: UsageEvent.Value] = [:]) {
        library.usage.count("feature.used", 1, attributes.merging(["feature": .word(.init(f))]) { $1 })
    }

    /// Once per launch: an open, and the install or update it is the first launch of.
    func countLaunch(firstRun: Bool) {
        let d = UserDefaults.standard, now = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let before = d.string(forKey: "countedVersion")
        // Not for a throwaway library: it shares these settings with the real one, whose install would go uncounted.
        if ProcessInfo.processInfo.environment["SNATCH_HOME"] == nil {
            if before == nil { library.usage.count("app.installed", 1, ["new": .flag(firstRun)]) }
            else if let before, before != now { library.usage.count("app.updated", 1, ["from": .word(.version(before)), "to": .word(.version(now))]) }
            d.set(now, forKey: "countedVersion")
        }
        #if arch(arm64)
        let chip: UsageEvent.Word = "apple_silicon"
        #else
        let chip: UsageEvent.Word = "intel"
        #endif
        func connected(_ k: SourceKind) -> UsageEvent.Value { .int(catalog.count { $0.kind == k }) }
        library.usage.count("app.opened", 1, [
            "chip": .word(chip), "monitoring": .flag(monitoringOn), "agents": .flag(mcpEnabled), "countdown": .int(countdownSetting),
            "projects": .int(projects.count), "transcription": .word(.provider(transcriptionProvider)),
            "displays": connected(.display), "cameras": connected(.camera), "mics": connected(.microphone),
        ])
    }
}

/// What is counted and the switch for it, on the sheet everyone sees at first launch. Nothing is sent before that.
struct UsageNotice: View {
    static let policy = URL(string: "https://wesbos.github.io/snatch-cam/privacy.html")!
    @State private var on = Telemetry.usageOn
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "chart.bar").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.muted).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text("Share usage statistics").font(Theme.ui(13, .medium))
                Text("Opens, takes and features used, under a random ID. Never names, recordings or transcripts.")
                    .font(Theme.ui(11)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                Link("What is sent", destination: Self.policy).font(Theme.ui(11))
            }
            Spacer()
            Toggle("Share usage statistics", isOn: Binding(get: { on }, set: { on = $0; Telemetry.setUsage($0) }))
                .labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
    }
}
