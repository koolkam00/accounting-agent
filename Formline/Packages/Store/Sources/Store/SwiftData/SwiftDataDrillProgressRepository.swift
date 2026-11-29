#if canImport(SwiftData)
import Core
import Foundation
import SwiftData

/// `DrillProgressRepository` on the main SwiftData store.
@ModelActor
actor SwiftDataDrillProgressRepository: DrillProgressRepository {
    private let log = Log(category: "Store.Drills")

    func record(_ completion: DrillCompletion) throws {
        let payload = try PayloadCoding.encode(completion)
        if let existing = try entity(id: completion.id) {
            existing.drillID = completion.drillID
            existing.completedAt = completion.completedAt
            existing.payload = payload
        } else {
            modelContext.insert(DrillCompletionEntity(completionID: completion.id, drillID: completion.drillID,
                                                      completedAt: completion.completedAt, payload: payload))
        }
        try modelContext.saveOrRollBack()
    }

    func completions(forDrill drillID: String?) throws -> [DrillCompletion] {
        var descriptor = FetchDescriptor<DrillCompletionEntity>(sortBy: [SortDescriptor(\DrillCompletionEntity.completedAt, order: .reverse)])
        if let drillID {
            descriptor.predicate = #Predicate<DrillCompletionEntity> { $0.drillID == drillID }
        }
        var completions: [DrillCompletion] = []
        for entity in try modelContext.fetch(descriptor) {
            do {
                completions.append(try PayloadCoding.decode(DrillCompletion.self, from: entity.payload, kind: .drillProgress,
                                                            id: entity.completionID.uuidString))
            } catch {
                log.error("Skipped a stored drill completion that could not be decoded")
            }
        }
        return completions.sorted(by: DrillCompletion.isOrderedNewestFirst)
    }

    @discardableResult
    func delete(id: UUID) throws -> Bool {
        guard let existing = try entity(id: id) else { return false }
        modelContext.delete(existing)
        try modelContext.saveOrRollBack()
        return true
    }

    func recordCounts() throws -> [RecordKind: Int] {
        [.drillProgress: try modelContext.fetchCount(FetchDescriptor<DrillCompletionEntity>())]
    }

    func deleteAll() throws {
        for entity in try modelContext.fetch(FetchDescriptor<DrillCompletionEntity>()) {
            modelContext.delete(entity)
        }
        try modelContext.saveOrRollBack()
    }

    private func entity(id: UUID) throws -> DrillCompletionEntity? {
        var descriptor = FetchDescriptor<DrillCompletionEntity>(predicate: #Predicate<DrillCompletionEntity> { $0.completionID == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }
}
#endif
