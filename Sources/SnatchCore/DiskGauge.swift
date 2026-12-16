import Foundation

/// Free space and the size of a take's folder, read in the background. macOS can take seconds to answer (a drive waking
/// up, or its purgeable space being added up), so nothing on the main thread, or holding a lock it needs, may ask directly.
public final class DiskGauge: @unchecked Sendable {
    public static let shared = DiskGauge()

    public struct Reading: Sendable {
        public var freeBytes: Int64?
        /// Nil when not asked for.
        public var folderBytes: Int64?
        /// When the reading was taken.
        public var at: Date
    }

    private struct Entry { var reading: Reading?; var started: Date? }
    private let entries = Locked<[String: Entry]>([:])
    private let read: @Sendable (URL, Bool) -> Reading

    init(read: @escaping @Sendable (URL, Bool) -> Reading = { url, folder in
        // Dated before the folder is measured: what is written meanwhile belongs to the next reading.
        let at = Date()
        return Reading(freeBytes: HealthMonitor.diskFree(url), folderBytes: folder ? HealthMonitor.folderBytes(url) : nil, at: at)
    }) { self.read = read }

    /// The last reading, at once; nil until there is one. One older than `maxAge` is renewed for the next caller,
    /// never two at a time for one folder.
    public func reading(_ url: URL, folder: Bool = false, maxAge: TimeInterval) -> Reading? {
        let key = url.path, now = Date()
        let (last, due): (Reading?, Bool) = entries.mutate { all in
            var e = all[key] ?? Entry()
            let stale = e.reading.map { now.timeIntervalSince($0.at) >= maxAge || (folder && $0.folderBytes == nil) } ?? true
            let due = stale && e.started == nil
            if due {
                e.started = now
                // Every take has a folder of its own: forget the ones nobody has asked about for a while.
                all = all.filter { $0.value.started != nil || now.timeIntervalSince($0.value.reading?.at ?? now) < 600 }
                all[key] = e
            }
            return (e.reading, due)
        }
        if due {
            DispatchQueue.global(qos: .utility).async { [self] in
                let r = read(url, folder)
                entries.mutate { $0[key] = Entry(reading: r) }
            }
        }
        return last
    }
}
