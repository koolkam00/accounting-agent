import Core
import Foundation

/// `PainJournalRepository` that keeps everything in memory. Flag gating is added by `RepositorySet`.
public actor InMemoryPainJournalRepository: PainJournalRepository {
    private var entriesByID: [UUID: PainEntry] = [:]
    private var savedPatterns: [StoredPainPattern] = []

    /// Starts empty.
    public init() {}

    public func save(_ entry: PainEntry) {
        entriesByID[entry.id] = entry
    }

    public func entry(id: UUID) -> PainEntry? {
        entriesByID[id]
    }

    public func entries() -> [PainEntry] {
        entriesByID.values.sorted(by: RecordOrdering.painEntries)
    }

    @discardableResult
    public func delete(id: UUID) -> Bool {
        entriesByID.removeValue(forKey: id) != nil
    }

    public func replacePatterns(_ patterns: [StoredPainPattern]) {
        savedPatterns = StoredPainPattern.deduplicated(patterns)
    }

    public func patterns() -> [StoredPainPattern] {
        savedPatterns.sorted(by: StoredPainPattern.isOrderedNewestFirst)
    }

    public func recordCounts() -> [RecordKind: Int] {
        [.painEntry: entriesByID.count, .painPattern: savedPatterns.count]
    }

    public func deleteAll() {
        entriesByID.removeAll()
        savedPatterns.removeAll()
    }
}
