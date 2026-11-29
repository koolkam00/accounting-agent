#if canImport(SwiftData)
import Core
import Foundation
import SwiftData

/// `PainJournalRepository` on the PAIN SwiftData store. Must be created with the pain container only:
/// its entities are not part of any other store's schema. Flag gating is added by `RepositorySet`.
@ModelActor
actor SwiftDataPainJournalRepository: PainJournalRepository {
    private let log = Log(category: "Store.PainJournal")

    func save(_ entry: PainEntry) throws {
        let payload = try PayloadCoding.encode(entry)
        if let existing = try entryEntity(id: entry.id) {
            existing.entryDate = entry.date
            existing.payload = payload
        } else {
            modelContext.insert(PainEntryEntity(entryID: entry.id, entryDate: entry.date, payload: payload))
        }
        try modelContext.saveOrRollBack()
    }

    func entry(id: UUID) throws -> PainEntry? {
        try entryEntity(id: id).map { try Self.entry(from: $0) }
    }

    func entries() throws -> [PainEntry] {
        let descriptor = FetchDescriptor<PainEntryEntity>(sortBy: [SortDescriptor(\PainEntryEntity.entryDate, order: .reverse)])
        var entries: [PainEntry] = []
        for entity in try modelContext.fetch(descriptor) {
            do {
                entries.append(try Self.entry(from: entity))
            } catch {
                log.error("Skipped a stored journal entry that could not be decoded")
            }
        }
        return entries.sorted(by: RecordOrdering.painEntries)
    }

    @discardableResult
    func delete(id: UUID) throws -> Bool {
        guard let existing = try entryEntity(id: id) else { return false }
        modelContext.delete(existing)
        try modelContext.saveOrRollBack()
        return true
    }

    /// One save for the whole replacement, so it is all or nothing: a failure leaves the saved patterns as they
    /// were. A pattern whose id is already stored is updated in place rather than deleted and inserted again,
    /// so a re-used id never meets its old row under the unique constraint.
    func replacePatterns(_ patterns: [StoredPainPattern]) throws {
        // Encode before touching the store: a pattern that cannot be encoded must not cost the saved ones.
        var replacements: [(pattern: StoredPainPattern, payload: Data)] = []
        for pattern in StoredPainPattern.deduplicated(patterns) {
            replacements.append((pattern, try PayloadCoding.encode(pattern)))
        }
        var stored: [UUID: PainPatternEntity] = [:]
        for entity in try modelContext.fetch(FetchDescriptor<PainPatternEntity>()) {
            stored[entity.patternID] = entity
        }
        for replacement in replacements {
            if let existing = stored.removeValue(forKey: replacement.pattern.id) {
                existing.computedAt = replacement.pattern.computedAt
                existing.payload = replacement.payload
            } else {
                modelContext.insert(PainPatternEntity(patternID: replacement.pattern.id, computedAt: replacement.pattern.computedAt,
                                                      payload: replacement.payload))
            }
        }
        for leftover in stored.values {
            modelContext.delete(leftover)
        }
        try modelContext.saveOrRollBack()
    }

    func patterns() throws -> [StoredPainPattern] {
        var patterns: [StoredPainPattern] = []
        for entity in try modelContext.fetch(FetchDescriptor<PainPatternEntity>()) {
            do {
                patterns.append(try PayloadCoding.decode(StoredPainPattern.self, from: entity.payload, kind: .painPattern,
                                                         id: entity.patternID.uuidString))
            } catch {
                log.error("Skipped a stored pattern that could not be decoded")
            }
        }
        return patterns.sorted(by: StoredPainPattern.isOrderedNewestFirst)
    }

    func recordCounts() throws -> [RecordKind: Int] {
        [
            .painEntry: try modelContext.fetchCount(FetchDescriptor<PainEntryEntity>()),
            .painPattern: try modelContext.fetchCount(FetchDescriptor<PainPatternEntity>()),
        ]
    }

    func deleteAll() throws {
        for entity in try modelContext.fetch(FetchDescriptor<PainEntryEntity>()) {
            modelContext.delete(entity)
        }
        for entity in try modelContext.fetch(FetchDescriptor<PainPatternEntity>()) {
            modelContext.delete(entity)
        }
        try modelContext.saveOrRollBack()
    }

    private func entryEntity(id: UUID) throws -> PainEntryEntity? {
        var descriptor = FetchDescriptor<PainEntryEntity>(predicate: #Predicate<PainEntryEntity> { $0.entryID == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private static func entry(from entity: PainEntryEntity) throws -> PainEntry {
        try PayloadCoding.decode(PainEntry.self, from: entity.payload, kind: .painEntry, id: entity.entryID.uuidString)
    }
}
#endif
