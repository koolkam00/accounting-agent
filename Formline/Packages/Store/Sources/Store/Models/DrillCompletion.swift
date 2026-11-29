import Foundation

/// One time the runner marked a drill as done. Drill progress is the log of these.
public struct DrillCompletion: Codable, Sendable, Equatable, Identifiable, Hashable {
    /// Identity of this completion; recording the same id again replaces it.
    public var id: UUID
    /// Identifier of the drill in the drill library (drills.json).
    public var drillID: String
    /// When the runner marked the drill as done.
    public var completedAt: Date
    /// The session whose Focus suggested the drill, when known.
    public var sessionID: UUID?

    /// Creates a completion. `id` defaults to a new random id.
    public init(id: UUID = UUID(), drillID: String, completedAt: Date, sessionID: UUID? = nil) {
        self.id = id
        self.drillID = drillID
        self.completedAt = completedAt
        self.sessionID = sessionID
    }

    /// Newest first; ties broken by id so the order is stable.
    public static func isOrderedNewestFirst(_ lhs: DrillCompletion, _ rhs: DrillCompletion) -> Bool {
        if lhs.completedAt != rhs.completedAt { return lhs.completedAt > rhs.completedAt }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}

/// Summary of the completions of one drill.
public struct DrillProgress: Sendable, Equatable, Identifiable {
    /// Identifier of the drill in the drill library (drills.json).
    public var drillID: String
    /// How many times the drill was marked as done.
    public var completionCount: Int
    /// The most recent of those times.
    public var lastCompletedAt: Date

    /// Creates a summary; normally built by `summarize(_:)`.
    public init(drillID: String, completionCount: Int, lastCompletedAt: Date) {
        self.drillID = drillID
        self.completionCount = completionCount
        self.lastCompletedAt = lastCompletedAt
    }

    /// The drill id: there is one summary per drill.
    public var id: String { drillID }

    /// One entry per drill, ordered by drill id.
    public static func summarize(_ completions: [DrillCompletion]) -> [DrillProgress] {
        var byDrill: [String: DrillProgress] = [:]
        for completion in completions {
            if var progress = byDrill[completion.drillID] {
                progress.completionCount += 1
                progress.lastCompletedAt = max(progress.lastCompletedAt, completion.completedAt)
                byDrill[completion.drillID] = progress
            } else {
                byDrill[completion.drillID] = DrillProgress(drillID: completion.drillID, completionCount: 1, lastCompletedAt: completion.completedAt)
            }
        }
        return byDrill.values.sorted { $0.drillID < $1.drillID }
    }
}
