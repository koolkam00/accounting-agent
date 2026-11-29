/// Everything the iPhone and the Watch say to each other.
///
/// | message | sent by | purpose |
/// |---|---|---|
/// | `remoteCommand` | Watch | a button on the Watch remote |
/// | `captureState` | iPhone | what the remote shows: phase and readiness |
/// | `checkpoint` | iPhone | a tap on the wrist at a step of the capture |
/// | `liveForm` | either | one reading for the live form page |
///
/// A message travels inside a `WatchEnvelope`, which adds the schema version, an identifier and the send time.
public enum WatchMessage: Sendable, Equatable, Hashable {
    /// A button on the Watch remote.
    case remoteCommand(WatchRemoteCommand)
    /// The capture phase and how the live checks stand.
    case captureState(WatchCaptureState)
    /// A moment to confirm with a tap.
    case checkpoint(WatchCheckpointKind)
    /// Cadence, ground contact time and vertical oscillation, each when known.
    case liveForm(LiveFormSample)

    /// Which message this is, without its payload. The raw values are the wire tokens: add cases, never rename them.
    public enum Kind: String, Codable, Sendable, CaseIterable, Hashable {
        /// `WatchMessage.remoteCommand`
        case remoteCommand
        /// `WatchMessage.captureState`
        case captureState
        /// `WatchMessage.checkpoint`
        case checkpoint
        /// `WatchMessage.liveForm`
        case liveForm
    }

    /// Which message this is.
    public var kind: Kind {
        switch self {
        case .remoteCommand: .remoteCommand
        case .captureState: .captureState
        case .checkpoint: .checkpoint
        case .liveForm: .liveForm
        }
    }
}
