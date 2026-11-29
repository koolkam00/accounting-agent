import Core
import Foundation

/// The list orders every repository implementation returns, kept in one place so they cannot drift apart.
enum RecordOrdering {
    /// Most recently added first, then by name, then by id.
    static func shoes(_ lhs: Shoe, _ rhs: Shoe) -> Bool {
        if lhs.addedAt != rhs.addedAt { return lhs.addedAt > rhs.addedAt }
        if lhs.displayName != rhs.displayName { return lhs.displayName < rhs.displayName }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    /// Newest entry first, then by id.
    static func painEntries(_ lhs: PainEntry, _ rhs: PainEntry) -> Bool {
        if lhs.date != rhs.date { return lhs.date > rhs.date }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    /// Most recent workout first, then by workout id.
    static func driftReports(_ lhs: CachedDriftReport, _ rhs: CachedDriftReport) -> Bool {
        if lhs.report.workout.start != rhs.report.workout.start { return lhs.report.workout.start > rhs.report.workout.start }
        return lhs.workoutID.uuidString < rhs.workoutID.uuidString
    }

    static func workoutShoeTags(_ lhs: WorkoutShoeTag, _ rhs: WorkoutShoeTag) -> Bool {
        lhs.workoutID.uuidString < rhs.workoutID.uuidString
    }
}
