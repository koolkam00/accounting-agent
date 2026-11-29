import Core
import Foundation

/// One message on its way between the iPhone and the Watch, with what the other side needs to judge it:
/// which layout it was written in, an identifier to spot a duplicate, and when it was sent.
public struct WatchEnvelope: Sendable, Equatable, Hashable, Identifiable {
    /// The layout this build writes.
    public static let currentSchemaVersion = 1
    /// The layouts this build reads. Anything else is refused with `WatchCodingError.unsupportedSchemaVersion`.
    public static let supportedSchemaVersions: ClosedRange<Int> = 1...1

    /// The layout this envelope was written in. Always one of `supportedSchemaVersions`.
    public let schemaVersion: Int
    /// Unique per message. The same message delivered twice carries the same identifier.
    public let id: UUID
    /// When the sender handed the message to its transport, by the sender's clock.
    public let sentAt: Date
    /// What is being said.
    public let message: WatchMessage

    /// Makes an envelope in the current layout.
    /// - Parameters:
    ///   - id: Leave out for a fresh identifier; pass one to make tests repeatable.
    ///   - sentAt: Take this from an injected `DateProviding`, never from the wall clock directly.
    public init(id: UUID = UUID(), sentAt: Date, message: WatchMessage) {
        self.init(schemaVersion: Self.currentSchemaVersion, id: id, sentAt: sentAt, message: message)
    }

    /// Makes an envelope stamped with the clock's current time.
    public init(id: UUID = UUID(), message: WatchMessage, clock: any DateProviding) {
        self.init(id: id, sentAt: clock.now(), message: message)
    }

    /// For decoding: `schemaVersion` has already been checked against `supportedSchemaVersions`.
    init(schemaVersion: Int, id: UUID, sentAt: Date, message: WatchMessage) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.sentAt = sentAt
        self.message = message
    }

    /// Seconds between sending and `now`. Negative when the sender's clock is ahead of the receiver's.
    public func age(at now: Date) -> TimeInterval {
        now.timeIntervalSince(sentAt)
    }
}
