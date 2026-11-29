import WatchBridge

/// Reads streams without sleeping and without a way to hang on a finished stream.
enum StreamReading {
    /// Everything left in the stream, read to its end. Only returns once the stream has finished, so close the
    /// link (or use a transport whose stream is already finished) before calling this.
    static func drain(_ stream: AsyncStream<WatchEnvelope>) async -> [WatchEnvelope] {
        var received: [WatchEnvelope] = []
        for await envelope in stream {
            received.append(envelope)
        }
        return received
    }

    /// The next `count` envelopes, or fewer when the stream finishes first.
    static func next(_ count: Int, from stream: AsyncStream<WatchEnvelope>) async -> [WatchEnvelope] {
        var received: [WatchEnvelope] = []
        var iterator = stream.makeAsyncIterator()
        while received.count < count, let envelope = await iterator.next() {
            received.append(envelope)
        }
        return received
    }
}

/// The transport error a `send` threw, or `nil` when it went through or threw something else.
func transportError(_ send: () async throws -> Void) async -> WatchTransportError? {
    do {
        try await send()
        return nil
    } catch {
        return error as? WatchTransportError
    }
}
