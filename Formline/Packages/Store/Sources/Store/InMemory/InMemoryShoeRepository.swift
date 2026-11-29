import Core
import Foundation

/// `ShoeRepository` that keeps everything in memory.
public actor InMemoryShoeRepository: ShoeRepository {
    private var storage: [UUID: Shoe]

    /// Starts with `shoes`; when two share an id the later one wins.
    public init(shoes: [Shoe] = []) {
        storage = Dictionary(shoes.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
    }

    public func save(_ shoe: Shoe) {
        storage[shoe.id] = shoe
    }

    public func shoe(id: UUID) -> Shoe? {
        storage[id]
    }

    public func shoes(includingRetired: Bool) -> [Shoe] {
        storage.values
            .filter { includingRetired || $0.retiredAt == nil }
            .sorted(by: RecordOrdering.shoes)
    }

    @discardableResult
    public func delete(id: UUID) -> Bool {
        storage.removeValue(forKey: id) != nil
    }

    public func recordCounts() -> [RecordKind: Int] {
        [.shoe: storage.count]
    }

    public func deleteAll() {
        storage.removeAll()
    }
}
