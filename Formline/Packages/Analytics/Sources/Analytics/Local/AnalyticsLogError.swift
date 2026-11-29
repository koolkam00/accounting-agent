/// Problems with the local log that are specific to this package. File-system errors are passed through as
/// they come.
public enum AnalyticsLogError: Error, Sendable, Equatable {
    /// The log's URL names a folder, not a file. Nothing is written into it, read from it, or removed.
    case notAFile
}
