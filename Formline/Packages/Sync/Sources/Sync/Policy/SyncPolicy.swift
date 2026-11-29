/// Whether one kind of record may be sent to the runner's private iCloud database, under one set of flags.
///
/// Ask `SyncMapping.policy(for:flags:)`; do not build a policy by hand to decide what to send.
///
/// A policy speaks about a kind of record and about the feature flags, and about nothing else. `.never` is
/// final. `.allowed` is necessary but not sufficient: see the case below.
public enum SyncPolicy: Sendable, Equatable, Hashable {
    /// The record stays on the device, for the reason given.
    case never(SyncBlockReason)
    /// Records of this kind may be synced as far as the flags are concerned.
    ///
    /// Two things are left to the [v1.1] engine and are not decided here:
    /// - the runner's own choice. Spec §2.3 calls it "opt-in sync"; the flag only makes the feature exist.
    /// - which fields of the record are sent. The mapping cannot see inside a record. Free text the runner
    ///   typed (a session note may mention pain) and anything read from Apple Health must be left out of
    ///   what is sent, even when the record's kind is allowed.
    case allowed

    /// True only for `.allowed`.
    public var isAllowed: Bool {
        switch self {
        case .allowed: true
        case .never: false
        }
    }

    /// Why the record stays on the device; `nil` when it may sync.
    public var blockReason: SyncBlockReason? {
        switch self {
        case .never(let reason): reason
        case .allowed: nil
        }
    }
}
