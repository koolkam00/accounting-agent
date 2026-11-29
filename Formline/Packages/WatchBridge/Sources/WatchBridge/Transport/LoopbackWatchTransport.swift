/// One end of an in-memory link, for tests and the simulator. What one end sends, the other receives, in order.
///
/// ```swift
/// let (phone, watch) = LoopbackWatchTransport.makePair()
/// try await watch.send(.remoteCommand(.start), clock: clock)
/// for await envelope in phone.incoming { … }
/// ```
///
/// Envelopes wait in the receiver's inbox until they are read, so a test may send first and read afterwards.
/// Nothing is ever dropped silently: when an inbox is full the sender gets `WatchTransportError.receiverBackedUp`.
/// Copies of an endpoint are the same endpoint.
public struct LoopbackWatchTransport: WatchTransport {
    /// Which end of the pair an endpoint is.
    public enum Role: String, Sendable, CaseIterable, Hashable {
        /// The iPhone's end.
        case phone
        /// The Watch's end.
        case watch
    }

    /// Unread envelopes an inbox holds before senders are refused.
    public static let defaultBufferLimit = 1024

    /// Which end of the pair this is.
    public let role: Role
    /// Envelopes sent by the other end, in the order they were sent. One reader; see `WatchTransport.incoming`.
    public let incoming: AsyncStream<WatchEnvelope>
    private let link: LoopbackLink

    private init(role: Role, incoming: AsyncStream<WatchEnvelope>, link: LoopbackLink) {
        self.role = role
        self.incoming = incoming
        self.link = link
    }

    /// Makes the two ends of a link.
    /// - Parameters:
    ///   - isReachable: Whether the link starts up. Change it later with `setReachable(_:)`.
    ///   - bufferLimit: Unread envelopes each inbox holds; values below 1 count as 1.
    public static func makePair(isReachable: Bool = true, bufferLimit: Int = defaultBufferLimit)
        -> (phone: LoopbackWatchTransport, watch: LoopbackWatchTransport) {
        let limit = max(1, bufferLimit)
        // "Oldest" keeps what is already waiting and turns away the newcomer, which `send` reports to its caller.
        let (phoneStream, phoneInbox) = AsyncStream<WatchEnvelope>.makeStream(bufferingPolicy: .bufferingOldest(limit))
        let (watchStream, watchInbox) = AsyncStream<WatchEnvelope>.makeStream(bufferingPolicy: .bufferingOldest(limit))
        let link = LoopbackLink(isConnected: isReachable, phoneInbox: phoneInbox, watchInbox: watchInbox)
        return (
            phone: LoopbackWatchTransport(role: .phone, incoming: phoneStream, link: link),
            watch: LoopbackWatchTransport(role: .watch, incoming: watchStream, link: link)
        )
    }

    /// True while the link is up and has not been closed. Both ends always agree.
    public var isReachable: Bool { link.isReachable }

    /// Delivers `envelope` to the other end's `incoming`.
    /// - Throws: `WatchTransportError.notReachable` while the link is down, `.closed` after `close()` or once
    ///   the other end stopped reading, `.receiverBackedUp` when the other end's inbox is full.
    ///   In every case the envelope was not delivered.
    public func send(_ envelope: WatchEnvelope) async throws {
        try link.deliver(envelope, from: role)
    }

    /// Takes the link down or brings it back up, for both ends: the Watch going out of range and returning.
    /// Envelopes delivered before the link went down stay readable.
    public func setReachable(_ reachable: Bool) {
        link.setConnected(reachable)
    }

    /// Ends the link for both ends, for good. Each `incoming` finishes after the envelopes already in it.
    public func close() {
        link.close()
    }
}
