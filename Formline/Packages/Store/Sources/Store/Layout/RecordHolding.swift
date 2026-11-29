import Core
import Foundation

/// Anything that persists records: the six repositories and the media folder.
/// Export, erase and the storage inventory work through this protocol so no holder can be forgotten.
public protocol RecordHolding: Sendable {
    /// Which repository this is. Fixed per protocol, not per implementation.
    static var repositoryKind: RepositoryKind { get }
    /// The record kinds this holder is responsible for.
    static var recordKinds: [RecordKind] { get }
    /// Stored records per kind. Contains an entry (possibly 0) for every kind in `recordKinds`.
    func recordCounts() async throws -> [RecordKind: Int]
    /// Permanently deletes every record this holder owns.
    func deleteAll() async throws
}

extension RecordHolding {
    /// By default exactly the kinds `RepositoryKind.holder(of:)` assigns to this repository.
    public static var recordKinds: [RecordKind] { repositoryKind.recordKinds }
    /// Where this holder keeps its records on the device.
    public static var location: StorageLocation { repositoryKind.location }
}
