import Core
import Foundation

/// The log of drills the runner marked as done (`RecordKind.drillProgress`). Main store.
public protocol DrillProgressRepository: RecordHolding {
    /// Stores the completion, replacing any stored completion with the same `id`.
    func record(_ completion: DrillCompletion) async throws
    /// Newest first. `nil` lists the completions of every drill.
    func completions(forDrill drillID: String?) async throws -> [DrillCompletion]
    /// Returns false when nothing was stored.
    @discardableResult
    func delete(id: UUID) async throws -> Bool
}

extension DrillProgressRepository {
    /// Drill completions are held by the `.drillProgress` repository.
    public static var repositoryKind: RepositoryKind { .drillProgress }

    /// Every completion of every drill, newest first.
    public func allCompletions() async throws -> [DrillCompletion] {
        try await completions(forDrill: nil)
    }

    /// One summary per drill that has at least one completion, ordered by drill id.
    public func progress() async throws -> [DrillProgress] {
        DrillProgress.summarize(try await completions(forDrill: nil))
    }
}
