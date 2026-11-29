import Foundation

/// Decides whether a received envelope is still worth acting on.
///
/// A link can hold a message back and deliver it later. A late `start` must not begin a recording, a late tap
/// on the wrist confirms nothing, and a late reading is not live. So those three kinds expire. A capture
/// state does not: the newest one is always the best knowledge there is, however old.
///
/// The rule: an envelope is fresh when the receiver's clock and the envelope's `sentAt` differ by no more than
/// the lifetime of its kind, in either direction. A message stamped further in the future than that is not
/// acted on either, because its real age cannot be judged. The cost is that remote commands are ignored while
/// the two clocks disagree by more than `remoteCommandLifetime`; a paired Watch keeps its clock set from
/// the iPhone, so that is the rare case and the safe way to fail.
public struct WatchFreshnessPolicy: Sendable, Equatable, Hashable {
    /// Seconds a `remoteCommand` stays valid.
    public var remoteCommandLifetime: TimeInterval
    /// Seconds a `checkpoint` stays valid.
    public var checkpointLifetime: TimeInterval
    /// Seconds a `liveForm` reading stays valid.
    public var liveFormLifetime: TimeInterval

    /// Makes a policy. The defaults: commands and checkpoints 5 s, live readings 10 s.
    public init(remoteCommandLifetime: TimeInterval = 5, checkpointLifetime: TimeInterval = 5, liveFormLifetime: TimeInterval = 10) {
        self.remoteCommandLifetime = remoteCommandLifetime
        self.checkpointLifetime = checkpointLifetime
        self.liveFormLifetime = liveFormLifetime
    }

    /// Seconds a message of this kind stays valid; `nil` for a kind that does not expire.
    public func lifetime(for kind: WatchMessage.Kind) -> TimeInterval? {
        switch kind {
        case .remoteCommand: remoteCommandLifetime
        case .captureState: nil
        case .checkpoint: checkpointLifetime
        case .liveForm: liveFormLifetime
        }
    }

    /// True when the envelope should still be acted on at `now` (the receiver's clock).
    public func isFresh(_ envelope: WatchEnvelope, at now: Date) -> Bool {
        guard let lifetime = lifetime(for: envelope.message.kind) else { return true }
        // An age that is not a finite number cannot be judged, so the envelope is not fresh, whatever the
        // lifetime. A lifetime that is not a number compares false, with the same result.
        let age = envelope.age(at: now)
        return age.isFinite && abs(age) <= lifetime
    }
}
