#if canImport(SwiftData)
import Foundation
import SwiftData

/// Which entities belong to which of the three stores. A store's `ModelContainer` is built from exactly its own
/// list, so an entity of one store cannot be saved into another.
enum StoreSchema {
    static func models(for database: StoreDatabase) -> [any PersistentModel.Type] {
        switch database {
        case .main: [SessionEntity.self, ShoeEntity.self, SettingEntity.self, DrillCompletionEntity.self]
        case .health: [DriftReportEntity.self, WorkoutShoeTagEntity.self, WatchMetricSeriesEntity.self]
        case .pain: [PainEntryEntity.self, PainPatternEntity.self]
        }
    }

    static func schema(for database: StoreDatabase) -> Schema {
        Schema(models(for: database))
    }
}
#endif
