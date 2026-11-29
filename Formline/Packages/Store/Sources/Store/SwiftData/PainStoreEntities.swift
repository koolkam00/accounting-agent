#if canImport(SwiftData)
import Foundation
import SwiftData

// Entities of the PAIN store: the pain journal. Device-only. This store has its own file and its own
// `ModelContainer`, created with `cloudKitDatabase: .none`, and is kept out of device backups.

/// One pain journal entry. `payload` is the JSON-encoded `PainEntry`.
@Model
final class PainEntryEntity {
    @Attribute(.unique) var entryID: UUID
    var entryDate: Date
    var payload: Data

    init(entryID: UUID, entryDate: Date, payload: Data) {
        self.entryID = entryID
        self.entryDate = entryDate
        self.payload = payload
    }
}

/// One saved pain pattern. `payload` is the JSON-encoded `StoredPainPattern`.
@Model
final class PainPatternEntity {
    @Attribute(.unique) var patternID: UUID
    var computedAt: Date
    var payload: Data

    init(patternID: UUID, computedAt: Date, payload: Data) {
        self.patternID = patternID
        self.computedAt = computedAt
        self.payload = payload
    }
}
#endif
