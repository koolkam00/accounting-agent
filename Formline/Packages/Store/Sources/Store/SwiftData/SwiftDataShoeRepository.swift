#if canImport(SwiftData)
import Core
import Foundation
import SwiftData

/// `ShoeRepository` on the main SwiftData store.
@ModelActor
actor SwiftDataShoeRepository: ShoeRepository {
    private let log = Log(category: "Store.Shoes")

    func save(_ shoe: Shoe) throws {
        let payload = try PayloadCoding.encode(shoe)
        if let existing = try entity(id: shoe.id) {
            existing.addedAt = shoe.addedAt
            existing.isRetired = shoe.retiredAt != nil
            existing.payload = payload
        } else {
            modelContext.insert(ShoeEntity(shoeID: shoe.id, addedAt: shoe.addedAt, isRetired: shoe.retiredAt != nil, payload: payload))
        }
        try modelContext.saveOrRollBack()
    }

    func shoe(id: UUID) throws -> Shoe? {
        try entity(id: id).map { try Self.shoe(from: $0) }
    }

    func shoes(includingRetired: Bool) throws -> [Shoe] {
        var descriptor = FetchDescriptor<ShoeEntity>(sortBy: [SortDescriptor(\ShoeEntity.addedAt, order: .reverse)])
        if !includingRetired {
            descriptor.predicate = #Predicate<ShoeEntity> { $0.isRetired == false }
        }
        var shoes: [Shoe] = []
        for entity in try modelContext.fetch(descriptor) {
            do {
                shoes.append(try Self.shoe(from: entity))
            } catch {
                log.error("Skipped a stored shoe that could not be decoded")
            }
        }
        return shoes.sorted(by: RecordOrdering.shoes)
    }

    @discardableResult
    func delete(id: UUID) throws -> Bool {
        guard let existing = try entity(id: id) else { return false }
        modelContext.delete(existing)
        try modelContext.saveOrRollBack()
        return true
    }

    func recordCounts() throws -> [RecordKind: Int] {
        [.shoe: try modelContext.fetchCount(FetchDescriptor<ShoeEntity>())]
    }

    func deleteAll() throws {
        for entity in try modelContext.fetch(FetchDescriptor<ShoeEntity>()) {
            modelContext.delete(entity)
        }
        try modelContext.saveOrRollBack()
    }

    private func entity(id: UUID) throws -> ShoeEntity? {
        var descriptor = FetchDescriptor<ShoeEntity>(predicate: #Predicate<ShoeEntity> { $0.shoeID == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private static func shoe(from entity: ShoeEntity) throws -> Shoe {
        try PayloadCoding.decode(Shoe.self, from: entity.payload, kind: .shoe, id: entity.shoeID.uuidString)
    }
}
#endif
