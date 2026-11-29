import Core
import Foundation

/// Analysed sessions (`RecordKind.session`). Lives in the main store; camera-derived, so it never holds
/// HealthKit or pain data.
public protocol SessionRepository: RecordHolding {
    /// Stores the session, replacing any stored session with the same `id`. Safe to repeat.
    func save(_ session: StoredSession) async throws
    /// Replaces a session that is already stored. Throws `StoreError.recordNotFound` when it is not, so an edit
    /// can never bring back a session that was deleted in the meantime.
    func update(_ session: StoredSession) async throws
    func session(id: UUID) async throws -> StoredSession?
    /// Sessions matching `query`, newest first (see `SessionQuery.apply(to:)`).
    func sessions(matching query: SessionQuery) async throws -> [StoredSession]
    /// Removes the record only; its media files are removed by `SessionLibrary`. Returns false when nothing was stored.
    @discardableResult
    func delete(id: UUID) async throws -> Bool
}

extension SessionRepository {
    public static var repositoryKind: RepositoryKind { .sessions }

    /// Every stored session, archived ones included, newest first.
    public func allSessions() async throws -> [StoredSession] {
        try await sessions(matching: .everything)
    }

    /// Just the analyses, newest first: the history that comparisons and the personal baseline are built from.
    public func analyses(matching query: SessionQuery = .history) async throws -> [SessionAnalysis] {
        try await sessions(matching: query).map(\.analysis)
    }
}
