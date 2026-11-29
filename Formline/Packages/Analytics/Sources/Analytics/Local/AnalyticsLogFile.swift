import Foundation

/// The local log on disk: one JSON record per line, oldest first, in a plain file on this device (never a
/// folder, never a symbolic link).
///
/// Stateless: every call looks at the file as it is, so the file may be removed or replaced from outside.
/// Callers serialise access (`LocalAnalyticsSink` holds its lock around every call).
struct AnalyticsLogFile: Sendable {
    /// Smallest size limit accepted; leaves room for several records after a trim.
    static let minimumByteLimit = 1024
    private static let newline: UInt8 = 0x0A

    let url: URL
    /// The file is trimmed to its newest lines whenever an append takes it past this size.
    let maximumBytes: Int

    /// `nil` unless `url` is a file URL: the log is only ever a local file.
    init?(url: URL, maximumBytes: Int) {
        guard url.isFileURL else { return nil }
        self.url = url
        self.maximumBytes = Self.clampedLimit(maximumBytes)
    }

    static func clampedLimit(_ bytes: Int) -> Int {
        max(minimumByteLimit, bytes)
    }

    // MARK: Writing

    /// Adds one record as the last line, creating the file and its folder when needed.
    func append(_ record: AnalyticsRecord) throws {
        var line = try Self.encode(record)
        line.append(Self.newline)
        guard try fileExists() else {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: nil)
            try replaceContents(with: line)
            return
        }
        if try appendToExistingFile(line) > maximumBytes {
            try trim()
        }
    }

    /// Removes the file. Nothing happens when there is none.
    func remove() throws {
        guard try fileExists() else { return }
        try FileManager.default.removeItem(at: url)
    }

    // MARK: Reading

    /// Every readable record, oldest first, and the number of lines that could not be read.
    func read() throws -> AnalyticsStoredLog {
        let decoder = JSONDecoder()
        var records: [AnalyticsRecord] = []
        var unreadable = 0
        for line in try lines() {
            if let record = try? decoder.decode(AnalyticsRecord.self, from: Data(line)) {
                records.append(record)
            } else {
                unreadable += 1
            }
        }
        return AnalyticsStoredLog(records: records, unreadableLineCount: unreadable)
    }

    /// The file exactly as it is on disk; empty when there is none.
    func text() throws -> String {
        String(decoding: try contents(), as: UTF8.self)
    }

    static func encode(_ record: AnalyticsRecord) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(record)
    }

    // MARK: Internals

    /// False when nothing is at `url`. Throws when `url` names a folder (it ends in a slash, or a folder is
    /// there), so that a folder passed by mistake is never written into, read as a log, removed with
    /// everything in it, or shadowed by a file of the same name.
    ///
    /// Also throws when a symbolic link is at `url`, whatever it points to. Through a link, appends would land
    /// in a file somewhere else, a rewrite would replace the link and leave that file behind, and `remove`
    /// would take away only the link: the events would outlive "clear". (Links further up the path are fine.)
    private func fileExists() throws -> Bool {
        guard !url.hasDirectoryPath else { throw AnalyticsLogError.notAFile }
        guard (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) == nil else {
            throw AnalyticsLogError.notAFile
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return false }
        guard !isDirectory.boolValue else { throw AnalyticsLogError.notAFile }
        return true
    }

    private func contents() throws -> Data {
        guard try fileExists() else { return Data() }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try handle.readToEnd() ?? Data()
    }

    private func lines() throws -> [Data] {
        try contents().split(separator: Self.newline, omittingEmptySubsequences: true)
    }

    /// Appends to a file that exists and returns its new size in bytes.
    private func appendToExistingFile(_ line: Data) throws -> Int {
        let handle = try FileHandle(forUpdating: url)
        defer { try? handle.close() }
        let end = try handle.seekToEnd()
        var payload = line
        if end > 0 {
            // A last line cut short (the app was stopped mid-write) must not swallow the new record.
            try handle.seek(toOffset: end - 1)
            if try handle.read(upToCount: 1)?.first != Self.newline {
                payload.insert(Self.newline, at: payload.startIndex)
            }
            _ = try handle.seekToEnd()
        }
        try handle.write(contentsOf: payload)
        return Int(clamping: end) + payload.count
    }

    /// Rewrites the file with only its newest lines, so that it fits in half the size limit.
    /// The newest line is always kept.
    private func trim() throws {
        let budget = maximumBytes / 2
        var kept: [Data] = []
        var size = 0
        for line in try lines().reversed() {
            let cost = line.count + 1
            if !kept.isEmpty, size + cost > budget { break }
            kept.append(line)
            size += cost
        }
        var data = Data()
        data.reserveCapacity(size)
        for line in kept.reversed() {
            data.append(line)
            data.append(Self.newline)
        }
        try replaceContents(with: data)
    }

    /// Writes the whole file in one step. A file written this way is a new file, so the flag that asks for it
    /// to be left out of device backups is set again every time.
    private func replaceContents(with data: Data) throws {
        try data.write(to: url, options: [.atomic])
        #if os(iOS) || os(watchOS)
        do {
            try Self.excludeFromBackup(url)
        } catch {
            // A log that could not be flagged is not kept at all.
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        #endif
    }

    #if os(iOS) || os(watchOS)
    /// Device backups can be stored off the device; the log should not be in them. (A Watch is backed up
    /// through its iPhone.)
    ///
    /// This is the call Apple documents for the purpose ("Optimizing Your App's Data for iCloud Backup"), with
    /// the limits Apple documents for it: the flag is "guidance to the system", "not a mechanism to guarantee
    /// those items never appear in a backup", and `setResourceValues` ignores, without an error, a property the
    /// file's volume does not support. Only a folder that backups leave out by default (the app's Caches folder)
    /// adds to it, and choosing the folder is the app's job: see `LocalAnalyticsSink`.
    private static func excludeFromBackup(_ url: URL) throws {
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var target = url
        try target.setResourceValues(values)
    }
    #endif
}
