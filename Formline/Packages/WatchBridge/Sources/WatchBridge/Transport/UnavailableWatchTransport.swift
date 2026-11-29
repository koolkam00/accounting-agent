/// The MVP default: there is no Watch link, so nothing is sent and nothing arrives.
///
/// It has no stored state and takes no flags, so no flag can make it do anything.
public struct UnavailableWatchTransport: WatchTransport {
    /// Makes the transport. There is nothing to configure.
    public init() {}

    /// Always `false`.
    public var isReachable: Bool { false }

    /// A stream that has already ended: reading it returns at once with nothing.
    public var incoming: AsyncStream<WatchEnvelope> {
        AsyncStream { continuation in continuation.finish() }
    }

    /// Never sends.
    /// - Throws: always `WatchTransportError.unavailable`.
    public func send(_ envelope: WatchEnvelope) async throws {
        throw WatchTransportError.unavailable
    }
}
