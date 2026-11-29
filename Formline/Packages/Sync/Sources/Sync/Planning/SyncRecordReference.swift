import Core
import Foundation

/// Points at one stored record that has changed on this device.
///
/// It carries the record's kind and an identifier, never the record's contents, so deciding what may be
/// sent needs no access to the data itself.
public struct SyncRecordReference: Codable, Sendable, Hashable {
    /// The kind of record. This alone decides whether it may leave the device.
    public var kind: RecordKind
    /// The record's identifier within its kind: a UUID string, or a fixed key for a one-of-a-kind record
    /// such as the preferences. Opaque here; it must never hold anything the runner typed.
    public var identifier: String

    /// A reference to the record of `kind` with this identifier.
    public init(kind: RecordKind, identifier: String) {
        self.kind = kind
        self.identifier = identifier
    }

    /// A reference to a record whose identifier is a UUID (sessions, shoes, pain entries).
    public init(kind: RecordKind, id: UUID) {
        self.init(kind: kind, identifier: id.uuidString)
    }
}
