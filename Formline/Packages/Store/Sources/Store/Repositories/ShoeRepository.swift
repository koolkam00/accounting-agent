import Core
import Foundation

/// The runner's shoes (`RecordKind.shoe`). Main store.
public protocol ShoeRepository: RecordHolding {
    /// Stores the shoe, replacing any stored shoe with the same `id`.
    func save(_ shoe: Shoe) async throws
    /// The stored shoe, or `nil` when none has this id.
    func shoe(id: UUID) async throws -> Shoe?
    /// Most recently added first. Retired shoes are left out unless asked for.
    func shoes(includingRetired: Bool) async throws -> [Shoe]
    /// Removes the shoe only. Sessions and workouts tagged with it keep the id; an unknown id means "no shoe".
    /// Returns false when nothing was stored.
    @discardableResult
    func delete(id: UUID) async throws -> Bool
}

extension ShoeRepository {
    /// Shoes are held by the `.shoes` repository.
    public static var repositoryKind: RepositoryKind { .shoes }

    /// Every shoe, retired ones included.
    public func allShoes() async throws -> [Shoe] {
        try await shoes(includingRetired: true)
    }
}
