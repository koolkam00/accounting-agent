import Core
import Foundation

/// `DrillProgressRepository` that keeps everything in memory.
public actor InMemoryDrillProgressRepository: DrillProgressRepository {
    private var storage: [UUID: DrillCompletion]

    /// Starts with `completions`; when two share an id the later one wins.
    public init(completions: [DrillCompletion] = []) {
        storage = Dictionary(completions.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
    }

    public func record(_ completion: DrillCompletion) {
        storage[completion.id] = completion
    }

    public func completions(forDrill drillID: String?) -> [DrillCompletion] {
        storage.values
            .filter { drillID == nil || $0.drillID == drillID }
            .sorted(by: DrillCompletion.isOrderedNewestFirst)
    }

    @discardableResult
    public func delete(id: UUID) -> Bool {
        storage.removeValue(forKey: id) != nil
    }

    public func recordCounts() -> [RecordKind: Int] {
        [.drillProgress: storage.count]
    }

    public func deleteAll() {
        storage.removeAll()
    }
}
