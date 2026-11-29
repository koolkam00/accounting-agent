import Foundation

/// Fans entitlement states out to any number of `AsyncStream` subscribers and remembers the latest one.
///
/// - A new stream gets the latest state immediately (if there is one), then every change.
/// - Publishing the state that is already the latest does nothing.
/// - `publish(_:ticket:)` lets concurrent readers of a slow source publish without an older read overwriting a
///   newer one: take a ticket BEFORE reading, publish with it afterwards; a result is dropped when a read that
///   started later has already been published.
///
/// `@unchecked Sendable`: every stored property is read and written only inside `lock`.
final class EntitlementBroadcaster: @unchecked Sendable {
    private let lock = NSLock()
    private var latest: EntitlementState?
    private var continuations: [UInt64: AsyncStream<EntitlementState>.Continuation] = [:]
    private var nextSubscriberID: UInt64 = 0
    private var nextTicket: UInt64 = 1
    private var newestPublishedTicket: UInt64 = 0
    private var isFinished = false

    init(initial: EntitlementState? = nil) {
        latest = initial
    }

    /// The latest published state, if any.
    var current: EntitlementState? {
        lock.withLock { latest }
    }

    /// Number of open streams (for tests).
    var subscriberCount: Int {
        lock.withLock { continuations.count }
    }

    /// A new stream: the latest state first (when known), then every change, until `finish()`.
    func stream() -> AsyncStream<EntitlementState> {
        let (stream, continuation) = AsyncStream<EntitlementState>.makeStream(bufferingPolicy: .unbounded)
        let subscriberID: UInt64? = lock.withLock {
            guard !isFinished else { return nil }
            let id = nextSubscriberID
            nextSubscriberID += 1
            continuations[id] = continuation
            // Yielded inside the lock so a concurrent publish cannot slip in front of the replayed value.
            if let latest { continuation.yield(latest) }
            return id
        }
        guard let subscriberID else {
            continuation.finish()
            return stream
        }
        continuation.onTermination = { [weak self] _ in self?.removeSubscriber(subscriberID) }
        return stream
    }

    /// Publishes `state` unless it equals the latest one.
    func publish(_ state: EntitlementState) {
        lock.withLock { publishLocked(state) }
    }

    /// A ticket for one read of the source. Later tickets are larger.
    func makeTicket() -> UInt64 {
        lock.withLock {
            let ticket = nextTicket
            nextTicket += 1
            return ticket
        }
    }

    /// Publishes the result of the read that took `ticket`, unless a read with a later ticket was published first.
    /// Returns whether the result was accepted.
    @discardableResult
    func publish(_ state: EntitlementState, ticket: UInt64) -> Bool {
        lock.withLock {
            guard ticket > newestPublishedTicket else { return false }
            newestPublishedTicket = ticket
            publishLocked(state)
            return true
        }
    }

    /// Ends every open stream. Streams requested afterwards finish at once.
    func finish() {
        let open: [AsyncStream<EntitlementState>.Continuation] = lock.withLock {
            isFinished = true
            let values = Array(continuations.values)
            continuations.removeAll()
            return values
        }
        // Outside the lock: finishing runs each stream's termination handler, which takes the lock.
        for continuation in open { continuation.finish() }
    }

    /// Caller holds `lock`.
    private func publishLocked(_ state: EntitlementState) {
        guard !isFinished, latest != state else { return }
        latest = state
        for continuation in continuations.values { continuation.yield(state) }
    }

    private func removeSubscriber(_ id: UInt64) {
        lock.withLock { continuations[id] = nil }
    }
}
