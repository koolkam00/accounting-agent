import Core
import Foundation

/// One end of the link between the iPhone and the Watch.
///
/// The MVP has two implementations, neither of which touches a Watch framework: `UnavailableWatchTransport`
/// (the default: there is no Watch app yet) and `LoopbackWatchTransport` (tests and the simulator).
/// The adapter over Apple's Watch link arrives with the Watch app in v1.1, behind flag `watchCompanion`.
public protocol WatchTransport: Sendable {
    /// True when the other side can receive a message right now.
    var isReachable: Bool { get }

    /// Envelopes from the other side, in the order they arrived. The stream ends when the link ends.
    ///
    /// There is one stream per endpoint and it has one reader: iterate it from a single task. An envelope goes
    /// to whichever iterator asks first, so two readers would each see only part of the conversation.
    var incoming: AsyncStream<WatchEnvelope> { get }

    /// Hands an envelope to the link. Returns once the link has accepted it, which is not a promise that the
    /// other side has acted on it.
    /// - Throws: `WatchTransportError` when the link cannot take the envelope.
    func send(_ envelope: WatchEnvelope) async throws
}

extension WatchTransport {
    /// Wraps `message` in an envelope stamped with the clock's current time, and sends it.
    /// - Returns: the envelope that was sent.
    @discardableResult
    public func send(_ message: WatchMessage, id: UUID = UUID(), clock: any DateProviding) async throws -> WatchEnvelope {
        let envelope = WatchEnvelope(id: id, message: message, clock: clock)
        try await send(envelope)
        return envelope
    }
}
