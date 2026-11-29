import Core
import Foundation

/// Keeps events on this device and nowhere else.
///
/// - In memory: the newest `capacity` events of this run of the app, in a ring that forgets the oldest.
/// - On disk, only when a file URL is given: one JSON line per event, appended to that file. The file is the
///   runner's to read (`storedLog()`, `storedText()`) and to remove (`clear()`). It is trimmed to its newest
///   lines when it grows past `maximumFileBytes`.
///
/// Device backups: on iOS and watchOS the file is flagged as one to leave out of backups each time it is
/// created or rewritten, and removed again if setting the flag fails. Apple documents that flag as guidance to
/// the system, not a guarantee. Where the log must stay out of backups, also keep it in a folder that backups
/// skip by default: the app's Caches folder. The system may empty that folder, which costs only the log.
///
/// `record` does its small file write on the calling thread. A write that fails is counted
/// (`fileWriteFailureCount`), never thrown; the event is still in memory.
///
/// Use one sink per log file: two sinks writing the same file do not coordinate with each other.
public final class LocalAnalyticsSink: AnalyticsSink, @unchecked Sendable {
    // @unchecked Sendable: `ring`, `failedFileWrites` and every use of `logFile` are guarded by `lock`.
    // All other stored properties are immutable and Sendable.

    /// Default number of events kept in memory.
    public static let defaultCapacity = 200
    /// Default size limit of the log file: 256 KiB, a few thousand events.
    public static let defaultMaximumFileBytes = 262_144
    /// Name of the log file when the sink is given a folder (`init(capacity:directory:maximumFileBytes:clock:)`).
    public static let defaultFileName = "analytics-events.jsonl"

    /// Number of events kept in memory. At least 1.
    public let capacity: Int
    /// Where the log file is, or `nil` when events are kept in memory only.
    public let fileURL: URL?
    /// Size past which the log file is trimmed to its newest lines. At least 1024.
    public let maximumFileBytes: Int

    private let clock: any DateProviding
    private let logFile: AnalyticsLogFile?
    private let lock = NSLock()
    private var ring: BoundedRing<AnalyticsRecord>
    private var failedFileWrites = 0

    /// - Parameters:
    ///   - capacity: events kept in memory; values below 1 count as 1.
    ///   - fileURL: the log file itself (not its folder) on this device, or `nil` for memory only. Anything
    ///     that is not a file URL is ignored (memory only). The file and its folder are created on the first
    ///     event. A URL that names a folder or a symbolic link is never written to: see
    ///     `AnalyticsLogError.notAFile`.
    ///   - maximumFileBytes: size limit of the file; values below 1024 count as 1024.
    ///   - clock: stamps each record.
    public init(capacity: Int = LocalAnalyticsSink.defaultCapacity,
                fileURL: URL? = nil,
                maximumFileBytes: Int = LocalAnalyticsSink.defaultMaximumFileBytes,
                clock: any DateProviding = SystemDateProvider()) {
        let ring = BoundedRing<AnalyticsRecord>(capacity: capacity)
        let logFile = fileURL.flatMap { AnalyticsLogFile(url: $0, maximumBytes: maximumFileBytes) }
        self.ring = ring
        self.capacity = ring.capacity
        self.logFile = logFile
        self.fileURL = logFile?.url
        self.maximumFileBytes = AnalyticsLogFile.clampedLimit(maximumFileBytes)
        self.clock = clock
    }

    /// Keeps the log in the file named `defaultFileName` inside `directory`. The folder is created on the
    /// first event. Everything else is as in `init(capacity:fileURL:maximumFileBytes:clock:)`.
    ///
    /// Prefer a folder inside the app's Caches folder (see "Device backups" above).
    public convenience init(capacity: Int = LocalAnalyticsSink.defaultCapacity,
                            directory: URL,
                            maximumFileBytes: Int = LocalAnalyticsSink.defaultMaximumFileBytes,
                            clock: any DateProviding = SystemDateProvider()) {
        self.init(capacity: capacity,
                  fileURL: directory.appendingPathComponent(LocalAnalyticsSink.defaultFileName, isDirectory: false),
                  maximumFileBytes: maximumFileBytes,
                  clock: clock)
    }

    /// Stamps the event, adds it to the memory ring and, when there is a log file, appends it there.
    public func record(_ event: AnalyticsEvent) {
        lock.withLock {
            let record = AnalyticsRecord(event: event, recordedAt: clock.now())
            ring.append(record)
            guard let logFile else { return }
            do {
                try logFile.append(record)
            } catch {
                failedFileWrites += 1
            }
        }
    }

    /// The newest events of this run of the app, oldest first; at most `capacity`.
    public func recentRecords() -> [AnalyticsRecord] {
        lock.withLock { ring.elements }
    }

    /// Everything in the log file, oldest first. Empty when there is no file. Reads the file on the calling thread.
    public func storedLog() throws -> AnalyticsStoredLog {
        try lock.withLock { try logFile?.read() ?? .empty }
    }

    /// The log file exactly as it is on disk (JSON lines), for showing to the runner. Empty when there is no file.
    public func storedText() throws -> String {
        try lock.withLock { try logFile?.text() ?? "" }
    }

    /// Forgets everything: empties the memory ring and removes the log file.
    /// Throws when the file could not be removed; the memory ring is empty either way.
    ///
    /// The sink stays usable: the next event starts a new file. When this is part of "delete everything",
    /// make it the last thing done with the sink (see `AnalyticsEvent.deleteAllCompleted`).
    public func clear() throws {
        try lock.withLock {
            ring.removeAll()
            failedFileWrites = 0
            try logFile?.remove()
        }
    }

    /// Events since creation or the last `clear()` that could not be written to the file.
    public var fileWriteFailureCount: Int {
        lock.withLock { failedFileWrites }
    }
}
