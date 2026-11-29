import Foundation

/// The shared middle of a loopback pair: two inboxes and the switches that say whether the link is up.
final class LoopbackLink: @unchecked Sendable {
    // @unchecked Sendable: `isConnected` and `isClosed` are read and written only inside `lock`. The two inbox
    // continuations are immutable and themselves safe to use from any thread.
    private let lock = NSLock()
    private var isConnected: Bool
    private var isClosed = false
    private let phoneInbox: AsyncStream<WatchEnvelope>.Continuation
    private let watchInbox: AsyncStream<WatchEnvelope>.Continuation

    init(isConnected: Bool, phoneInbox: AsyncStream<WatchEnvelope>.Continuation, watchInbox: AsyncStream<WatchEnvelope>.Continuation) {
        self.isConnected = isConnected
        self.phoneInbox = phoneInbox
        self.watchInbox = watchInbox
    }

    deinit {
        // Both endpoints are gone: nothing can arrive any more, so a reader that is still waiting is let go.
        phoneInbox.finish()
        watchInbox.finish()
    }

    var isReachable: Bool {
        lock.withLock { isConnected && !isClosed }
    }

    func setConnected(_ connected: Bool) {
        lock.withLock { isConnected = connected }
    }

    /// Puts `envelope` in the inbox of the side opposite `sender`.
    func deliver(_ envelope: WatchEnvelope, from sender: LoopbackWatchTransport.Role) throws(WatchTransportError) {
        let inbox = sender == .phone ? watchInbox : phoneInbox
        // Yielded inside the lock, so envelopes land in the inbox in the order their senders got the lock.
        let failure: WatchTransportError? = lock.withLock {
            if isClosed { return .closed }
            if !isConnected { return .notReachable }
            switch inbox.yield(envelope) {
            case .enqueued: return nil
            case .dropped: return .receiverBackedUp
            case .terminated: return .closed
            @unknown default: return .closed
            }
        }
        if let failure { throw failure }
    }

    /// Ends both inboxes. Envelopes already delivered can still be read; nothing more is accepted.
    func close() {
        lock.withLock { isClosed = true }
        phoneInbox.finish()
        watchInbox.finish()
    }
}
