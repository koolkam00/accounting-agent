/// A changed record that stays on the device, with the reason.
public struct WithheldRecord: Sendable, Hashable {
    /// The record that was held back.
    public let reference: SyncRecordReference
    /// Why it stays on the device.
    public let reason: SyncBlockReason

    /// Pairs a record with the reason it was held back.
    public init(reference: SyncRecordReference, reason: SyncBlockReason) {
        self.reference = reference
        self.reason = reason
    }
}
