/// What the local log file holds, read back for the runner.
public struct AnalyticsStoredLog: Sendable, Equatable {
    /// Oldest first.
    public let records: [AnalyticsRecord]
    /// Lines that could not be read as a record: a line cut short by a crash, or an event written by a newer
    /// version of the app. They stay in the file until it is cleared or trimmed.
    public let unreadableLineCount: Int

    /// - Parameters:
    ///   - records: the readable records, oldest first.
    ///   - unreadableLineCount: how many other lines the file holds.
    public init(records: [AnalyticsRecord], unreadableLineCount: Int = 0) {
        self.records = records
        self.unreadableLineCount = unreadableLineCount
    }

    /// What is read when there is no log file.
    public static let empty = AnalyticsStoredLog(records: [])

    /// True when the file holds nothing at all, readable or not.
    public var isEmpty: Bool { records.isEmpty && unreadableLineCount == 0 }
}
