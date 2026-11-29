/// A button on the Watch remote, sent from the Watch to the iPhone.
///
/// The iPhone's capture flow decides whether a command applies in its current phase; one that does not apply
/// is ignored. The raw values are the wire tokens: add cases, never rename them.
public enum WatchRemoteCommand: String, Codable, Sendable, CaseIterable, Hashable {
    /// Get ready and wait for `start`.
    case arm
    /// Begin recording.
    case start
    /// End the recording and keep the clip.
    case stop
    /// Abandon the capture and keep nothing.
    case cancel
}
