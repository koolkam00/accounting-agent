/// Why a transport did not take an envelope.
public enum WatchTransportError: Error, Equatable, Sendable, Hashable, CaseIterable {
    /// There is no Watch link in this build or on this device. Thrown by `UnavailableWatchTransport`.
    case unavailable
    /// The other side cannot receive right now (out of range, or its app is not running).
    case notReachable
    /// The link has ended: it was closed, or the other side stopped reading.
    case closed
    /// The other side has not read its earlier envelopes and already holds as many as the link keeps.
    /// The envelope was not delivered.
    case receiverBackedUp
}
