import Core

/// Filters changed records down to the ones `SyncMapping` allows under one snapshot of the flags.
///
/// A pure filter: order and repeats are kept, nothing is read from disk, nothing is sent.
public struct SyncPlanner: Sendable {
    /// The flag snapshot every decision of this planner uses.
    public let flags: FeatureFlags

    /// A planner for this snapshot of the flags. There is deliberately no default value: pass the app's snapshot.
    public init(flags: FeatureFlags) {
        self.flags = flags
    }

    /// Sorts every pending record into "may be sent" or "stays on the device, and why".
    public func plan(for pending: [SyncRecordReference]) -> SyncPlan {
        var recordsToSend: [SyncRecordReference] = []
        var withheld: [WithheldRecord] = []
        for reference in pending {
            switch SyncMapping.policy(for: reference.kind, flags: flags) {
            case .allowed:
                recordsToSend.append(reference)
            case .never(let reason):
                withheld.append(WithheldRecord(reference: reference, reason: reason))
            }
        }
        return SyncPlan(recordsToSend: recordsToSend, withheld: withheld)
    }

    /// The pending records that may be sent, in the order given. Shorthand for `plan(for:).recordsToSend`.
    public func allowedRecords(in pending: [SyncRecordReference]) -> [SyncRecordReference] {
        plan(for: pending).recordsToSend
    }
}
