import Core
import Foundation

/// Errors thrown by the Store package itself. Errors from the file system or SwiftData pass through unchanged.
public enum StoreError: Error, Equatable, Sendable {
    /// `update` (or a similar call) named a record that is not stored.
    case recordNotFound(RecordKind, id: String)
    /// A stored payload could not be decoded.
    case corruptPayload(RecordKind, id: String)
    /// A media file name that is empty, hidden, or tries to leave the media folder.
    case invalidFileName(String)
    /// A media file that should exist does not.
    case fileNotFound(String)
    /// A write to a repository whose feature flag is off.
    case featureDisabled(FeatureFlag)
}
