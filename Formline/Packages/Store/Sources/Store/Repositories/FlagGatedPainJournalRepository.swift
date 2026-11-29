import Core
import Foundation

/// Puts the pain journal behind its feature flags.
///
/// Rule: while flag `painJournal` is off nothing can be written to the journal, and patterns additionally need
/// flag `painPatterns`. Reading and deleting always work, so data written while a flag was on can still be
/// exported and erased after it is turned off.
public struct FlagGatedPainJournalRepository: PainJournalRepository {
    private let base: any PainJournalRepository
    private let flags: FeatureFlags

    public init(_ base: any PainJournalRepository, flags: FeatureFlags) {
        self.base = base
        self.flags = flags
    }

    public func save(_ entry: PainEntry) async throws {
        try require(.painJournal)
        try await base.save(entry)
    }

    public func replacePatterns(_ patterns: [StoredPainPattern]) async throws {
        try require(.painJournal)
        try require(.painPatterns)
        try await base.replacePatterns(patterns)
    }

    public func entry(id: UUID) async throws -> PainEntry? { try await base.entry(id: id) }
    public func entries() async throws -> [PainEntry] { try await base.entries() }
    public func patterns() async throws -> [StoredPainPattern] { try await base.patterns() }

    @discardableResult
    public func delete(id: UUID) async throws -> Bool { try await base.delete(id: id) }
    public func recordCounts() async throws -> [RecordKind: Int] { try await base.recordCounts() }
    public func deleteAll() async throws { try await base.deleteAll() }

    private func require(_ flag: FeatureFlag) throws {
        guard flags.isEnabled(flag) else { throw StoreError.featureDisabled(flag) }
    }
}
