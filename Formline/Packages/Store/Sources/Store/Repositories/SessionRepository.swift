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
    /// The stored session, or `nil` when none has this id. Throws `StoreError.corruptPayload` when the session
    /// is stored but its analysis cannot be decoded.
    func session(id: UUID) async throws -> StoredSession?
    /// Sessions matching `query`, newest first (see `SessionQuery.apply(to:)`). A stored session whose analysis
    /// cannot be decoded is left out of the list; it is still counted, erased and covered by
    /// `referencedMediaFiles()`.
    func sessions(matching query: SessionQuery) async throws -> [StoredSession]
    /// Every media file any stored session refers to, archived sessions included.
    ///
    /// Read from the stored records themselves, never from the decoded analyses: a session whose analysis can no
    /// longer be decoded still owns its video, pose track and thumbnail, so they must never be taken for orphans.
    func referencedMediaFiles() async throws -> Set<MediaFile>
    /// Removes the record only; its media files are removed by `SessionLibrary`. Returns false when nothing was stored.
    @discardableResult
    func delete(id: UUID) async throws -> Bool
}

extension SessionRepository {
    /// Sessions are held by the `.sessions` repository.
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
