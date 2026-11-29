import Core
import Foundation

/// [v1.1, flag `painJournal`] The pain journal (`RecordKind.painEntry`, `.painPattern`).
///
/// Lives in its own store, apart from everything else. Device-only: never attached to CloudKit, never offered to
/// sync, excluded from device backups. Wherever its contents are shown, the pain banner is shown with them.
public protocol PainJournalRepository: RecordHolding {
    /// Stores the entry, replacing any stored entry with the same `id`.
    func save(_ entry: PainEntry) async throws
    /// The stored entry, or `nil` when none has this id.
    func entry(id: UUID) async throws -> PainEntry?
    /// Newest first.
    func entries() async throws -> [PainEntry]
    /// Returns false when nothing was stored.
    @discardableResult
    func delete(id: UUID) async throws -> Bool

    /// [flag `painPatterns`] Replaces every saved pattern. Patterns are recomputed as a whole, never edited.
    func replacePatterns(_ patterns: [StoredPainPattern]) async throws
    /// Newest first.
    func patterns() async throws -> [StoredPainPattern]
}

extension PainJournalRepository {
    /// Pain entries and patterns are held by the `.painJournal` repository.
    public static var repositoryKind: RepositoryKind { .painJournal }
}
