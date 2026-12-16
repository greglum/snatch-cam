import AppKit
import IOKit
import AVFoundation
import CoreGraphics
import Foundation

public enum SourceKind: String, Codable, Sendable {
    case display, window, camera, microphone, systemAudio
    /// Recorded with screen capture, and set up the same way: a display (or an area of one) and a window.
    public var isScreen: Bool { self == .display || self == .window }
}

/// A part of a display, in its pixels from the top left corner.
public struct ScreenArea: Codable, Sendable, Hashable {
    public var x, y, width, height: Int
    /// The encoder takes no smaller picture than about this.
    public static let smallest = 128

    public init(x: Int, y: Int, width: Int, height: Int) { self.x = x; self.y = y; self.width = width; self.height = height }

    /// The same area on a display of this size: even numbers, moved or cut where the display has become smaller.
    public func fitted(to size: (width: Int, height: Int)) -> ScreenArea {
        let w = max(min(width, size.width), min(Self.smallest, size.width)) & ~1
        let h = max(min(height, size.height), min(Self.smallest, size.height)) & ~1
        return ScreenArea(x: max(0, min(x, size.width - w)), y: max(0, min(y, size.height - h)), width: w, height: h)
    }

    /// "1920×1080 at 100, 200"
    public var label: String { "\(width)×\(height) at \(x), \(y)" }

    /// "1920x1080+100+200", for an area of the main display, or "RD280U@1920x1080+100+200".
    public static func parse(_ s: String) throws -> (display: String?, area: ScreenArea) {
        guard let m = try? #/(?:(.*)@)?(\d{1,5})[x×](\d{1,5})\+(\d{1,5})\+(\d{1,5})/#.wholeMatch(in: s.trimmingCharacters(in: .whitespaces)),
              let w = Int(m.2), let h = Int(m.3), let x = Int(m.4), let y = Int(m.5) else {
            throw SnatchError.capture("area: WIDTHxHEIGHT+X+Y in pixels, or DISPLAY@WIDTHxHEIGHT+X+Y; got \"\(s)\"")
        }
        guard w >= smallest, h >= smallest else { throw SnatchError.capture("area: at least \(smallest)×\(smallest) pixels; got \(w)×\(h)") }
        return (m.1.map { $0.trimmingCharacters(in: .whitespaces) }.flatMap { $0.isEmpty ? nil : $0 }, ScreenArea(x: x, y: y, width: w, height: h))
    }
}

/// A capturable device plus the identifiers used to find it again when its USB location or display ID changes.
public struct SourceInfo: Codable, Sendable {
    public var kind: SourceKind
    /// Session-local ID: CGDirectDisplayID for displays, CGWindowID for windows, AVCaptureDevice.uniqueID otherwise.
    public var id: String
    public var name: String
    public var detail: String
    public var fingerprint: DeviceFingerprint
    /// Listed, but won't send anything now (e.g. a virtual camera whose app isn't running). Not saved with scenes.
    public var unavailable: String? = nil

    enum CodingKeys: String, CodingKey { case kind, id, name, detail, fingerprint }
}

public struct DeviceFingerprint: Codable, Sendable, Hashable {
    /// Tier 1: exact (display UUID, or AVCaptureDevice.uniqueID which embeds the USB location for USB devices).
    public var exactID: String?
    /// Tier 2: vendor + model (+ serial when exposed).
    public var vendorModel: String?
    /// Tier 3: the human name.
    public var name: String
}

public enum MatchTier: String, Codable, Sendable { case exact, vendorModel, name, fuzzyName }

public enum SourceCatalog {
    /// Everything that can be recorded now. With the open windows, whose titles say what someone is doing.
    public static func all() -> [SourceInfo] { devices() + windows() }

    /// The hardware (and system audio).
    public static func devices() -> [SourceInfo] {
        displays() + cameras() + microphones() + [systemAudio()]
    }

    /// Windows of apps, front to back. Those on other Spaces and minimised ones too, if they have a title. (Titles need the
    /// Screen Recording permission.)
    public static func windows() -> [SourceInfo] { openWindows().map(\.source) }

    /// The ones showing now, front to back, and where: in points from the top left of the main display.
    public static func windowsOnScreen() -> [(source: SourceInfo, bounds: CGRect, pid: pid_t)] {
        openWindows(.optionOnScreenOnly)
    }

    private static func openWindows(_ which: CGWindowListOption = .optionAll) -> [(source: SourceInfo, bounds: CGRect, pid: pid_t)] {
        guard let list = CGWindowListCopyWindowInfo([which, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        let apps = Dictionary(NSWorkspace.shared.runningApplications.map { ($0.processIdentifier, $0) }, uniquingKeysWith: { a, _ in a })
        return list.compactMap { w in
            guard w[kCGWindowLayer as String] as? Int == 0, (w[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let number = w[kCGWindowNumber as String] as? UInt32, let pid = w[kCGWindowOwnerPID as String] as? pid_t,
                  let app = apps[pid], app.activationPolicy != .prohibited, let bounds = bounds(of: w), bounds.width >= 100, bounds.height >= 80 else { return nil }
            let title = (w[kCGWindowName as String] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty || w[kCGWindowIsOnscreen as String] as? Bool == true else { return nil }
            let owner = app.localizedName ?? w[kCGWindowOwnerName as String] as? String ?? "App", bundle = app.bundleIdentifier ?? owner
            let name = title.isEmpty || title == owner ? owner : "\(owner) — \(title)", k = scale(at: CGPoint(x: bounds.midX, y: bounds.midY))
            let source = SourceInfo(kind: .window, id: String(number), name: name, detail: "\(Int(bounds.width * k))×\(Int(bounds.height * k))",
                              // Numbers are used again after a restart: only with its app does one mean the same window.
                              fingerprint: DeviceFingerprint(exactID: "\(bundle)|\(number)", vendorModel: bundle, name: name))
            return (source, bounds, pid)
        }
    }

    private static func bounds(of window: [String: Any]) -> CGRect? {
        (window[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
    }

    /// Where a window is now, in points from the top left of the main display. nil when it is gone or not showing.
    public static func windowBounds(_ id: CGWindowID) -> CGRect? {
        guard let w = (CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]])?.first, w[kCGWindowIsOnscreen as String] as? Bool == true else { return nil }
        return bounds(of: w)
    }

    /// Pixels per point of the display at this point.
    static func scale(at p: CGPoint) -> Double {
        var id = CGMainDisplayID(), n: UInt32 = 0
        if CGGetDisplaysWithPoint(p, 1, &id, &n) != .success || n == 0 { id = CGMainDisplayID() }
        return pixelsPerPoint(id)
    }

    public static func pixelsPerPoint(_ id: CGDirectDisplayID) -> Double {
        guard let mode = CGDisplayCopyDisplayMode(id), mode.width > 0 else { return 1 }
        return Double(mode.pixelWidth) / Double(mode.width)
    }

    /// The name of the app a window belongs to.
    public static func appName(_ window: SourceInfo) -> String { window.name.components(separatedBy: " — ").first ?? window.name }

    public static func displays() -> [SourceInfo] {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        return ids.map { id in
            let mode = CGDisplayCopyDisplayMode(id)
            let w = mode?.pixelWidth ?? Int(CGDisplayPixelsWide(id))
            let h = mode?.pixelHeight ?? Int(CGDisplayPixelsHigh(id))
            let hz = mode?.refreshRate ?? 0
            let rotation = Int(CGDisplayRotation(id))
            let uuid = CGDisplayCreateUUIDFromDisplayID(id).flatMap { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String? }
            let vendor = CGDisplayVendorNumber(id), model = CGDisplayModelNumber(id), serial = CGDisplaySerialNumber(id)
            let name = displayName(id) ?? "Display \(id)"
            // Display modes already report rotated (as-seen) pixel sizes.
            let (pw, ph) = (w, h)
            return SourceInfo(
                kind: .display, id: String(id), name: name,
                detail: "\(pw)×\(ph) @ \(Int(hz.rounded())) Hz" + (rotation != 0 ? " · rotated \(rotation)°" : "") + (CGDisplayIsMain(id) != 0 ? " · main" : ""),
                fingerprint: DeviceFingerprint(exactID: uuid, vendorModel: "\(vendor):\(model):\(serial)", name: name))
        }
    }

    static func displayName(_ id: CGDirectDisplayID) -> String? {
        NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
        }?.localizedName
    }

    public static func cameras() -> [SourceInfo] {
        // Set on CI: macOS's camera service sometimes never answers on GitHub's (camera-less) runners, and waiting for it
        // holds up every test.
        if noDevices { return [] }
        let s = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.external, .builtInWideAngleCamera, .continuityCamera, .deskViewCamera],
            mediaType: .video, position: .unspecified)
        // A built-in camera with the lid closed is "suspended" and sends nothing: leave it out, like other apps do.
        return s.devices.filter { !$0.isSuspended }.map { d in
            let dims: [CMVideoDimensions] = d.formats.map { CMVideoFormatDescriptionGetDimensions($0.formatDescription) }
            let best: CMVideoDimensions? = dims.max { a, b in Int(a.width) * Int(a.height) < Int(b.width) * Int(b.height) }
            var parts: [String] = []
            if let best { parts.append("up to \(best.width)×\(best.height)") }
            if !d.manufacturer.isEmpty { parts.append(d.manufacturer) }
            return SourceInfo(
                kind: .camera, id: d.uniqueID, name: d.localizedName,
                detail: parts.joined(separator: " · "),
                fingerprint: DeviceFingerprint(exactID: d.uniqueID, vendorModel: d.modelID, name: d.localizedName),
                unavailable: virtualCameraAppMissing(d.localizedName))
        }
    }

    /// Whether the MacBook's lid is closed (its built-in camera and mic are then off).
    public static var lidClosed: Bool {
        let entry = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        defer { IOObjectRelease(entry) }
        return (IORegistryEntryCreateCFProperty(entry, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool) ?? false
    }

    /// Virtual cameras are always "connected" but only send frames while their app runs. `softwareOnly`: the maker
    /// sells no cameras, so any camera carrying the name is its app's. The others make real cameras too (Elgato
    /// Facecam, Insta360 Link 2; "OBSBOT" starts with "OBS"): only a name that says "virtual" is the app's.
    static let virtualCameraApps: [(match: String, app: String, bundles: [String], softwareOnly: Bool)] = [
        ("OBS", "OBS", ["com.obsproject.obs-studio"], false),
        ("Elgato", "Camera Hub", ["com.elgato.CameraHub"], false),
        ("Insta360", "Insta360 Link Controller", ["com.insta360.linkcontroller", "com.insta360.InsightStudio"], false),
        ("Camo", "Camo", ["com.reincubate.macos.cam"], true),
        ("mmhmm", "mmhmm", ["app.mmhmm.app"], true),
        ("Snap Camera", "Snap Camera", ["com.snap.SnapCamera"], true),
        ("Ecamm", "Ecamm Live", ["com.ecamm.EcammLive"], true),
    ]

    /// The app a camera of this name needs running, when the name is a virtual camera's.
    static func virtualCameraApp(_ name: String) -> (match: String, app: String, bundles: [String], softwareOnly: Bool)? {
        let saysVirtual = name.localizedCaseInsensitiveContains("virtual")
        return virtualCameraApps.first { saysVirtual ? name.localizedCaseInsensitiveContains($0.match) : $0.softwareOnly && name.hasPrefix($0.match) }
    }

    static func virtualCameraAppMissing(_ name: String) -> String? {
        guard let entry = virtualCameraApp(name) else { return nil }
        let running = NSWorkspace.shared.runningApplications
        let found = running.contains { app in
            entry.bundles.contains(app.bundleIdentifier ?? "") || (app.localizedName ?? "").localizedCaseInsensitiveContains(entry.match)
        }
        return found ? nil : "\(entry.app) isn't running"
    }

    /// Microphones are listed by the same service as cameras, so this skips both.
    private static var noDevices: Bool { ProcessInfo.processInfo.environment["SNATCH_NO_DEVICES"] != nil }

    public static func microphones() -> [SourceInfo] {
        if noDevices { return [] }
        let s = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified)
        // Our own private system-audio aggregate is visible to this process; it is not a microphone.
        return s.devices.filter { $0.localizedName != "Snatch Cam Tap" }.map { d in
            SourceInfo(kind: .microphone, id: d.uniqueID, name: d.localizedName,
                       detail: d.manufacturer,
                       fingerprint: DeviceFingerprint(exactID: d.uniqueID, vendorModel: d.modelID, name: d.localizedName))
        }
    }

    public static func systemAudio() -> SourceInfo {
        SourceInfo(kind: .systemAudio, id: "system", name: "System Audio", detail: "Core Audio process tap",
                   fingerprint: DeviceFingerprint(exactID: "system", vendorModel: nil, name: "System Audio"))
    }
}

public enum DeviceMatcher {
    /// Finds the best candidate for a stored fingerprint. Returns nil when nothing matches,
    /// and `ambiguous` when the best tier has more than one candidate (e.g. two identical webcams).
    public static func match(_ fp: DeviceFingerprint, in candidates: [SourceInfo]) -> (source: SourceInfo, tier: MatchTier, ambiguous: Bool)? {
        func pick(_ tier: MatchTier, _ pred: (SourceInfo) -> Bool) -> (SourceInfo, MatchTier, Bool)? {
            let hits = candidates.filter(pred)
            return hits.first.map { ($0, tier, hits.count > 1) }
        }
        if let id = fp.exactID, let r = pick(.exact, { $0.fingerprint.exactID == id }) { return r }
        if candidates.first?.kind == .window {
            // Opened again: the same app's window with the same title, or its only one. Never a guess among several, or
            // another app's: it would record something nobody chose.
            guard let app = fp.vendorModel else { return nil }
            if let r = pick(.vendorModel, { $0.fingerprint.vendorModel == app && $0.name == fp.name }) { return r.2 ? nil : r }
            return pick(.fuzzyName, { $0.fingerprint.vendorModel == app }).flatMap { $0.2 ? nil : $0 }
        }
        if let vm = fp.vendorModel, !vm.isEmpty, let r = pick(.vendorModel, { $0.fingerprint.vendorModel == vm && $0.fingerprint.name == fp.name }) { return r }
        if let r = pick(.name, { $0.name == fp.name }) { return r }
        let n = normalize(fp.name)
        return pick(.fuzzyName, { normalize($0.name) == n || normalize($0.name).contains(n) || n.contains(normalize($0.name)) })
    }

    /// Matches a free-text query typed by the user (CLI / MCP): exact id, exact name, then substring.
    public static func find(_ query: String, kind: SourceKind, in candidates: [SourceInfo]) -> SourceInfo? {
        let pool = candidates.filter { $0.kind == kind }
        let q = query.lowercased()
        return pool.first { $0.id == query }
            ?? pool.first { $0.name.lowercased() == q }
            ?? pool.first { $0.name.lowercased().contains(q) }
    }

    static func normalize(_ s: String) -> String {
        s.lowercased()
            .replacingOccurrences(of: #"\s*\(\d+\)$"#, with: "", options: .regularExpression)
            .filter { $0.isLetter || $0.isNumber }
    }
}
