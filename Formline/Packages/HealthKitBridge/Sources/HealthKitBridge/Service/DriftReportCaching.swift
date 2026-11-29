import Core
import Foundation

/// Where `DriftService` keeps finished reports so a workout is not re-analysed every time it is opened.
///
/// Deliberately small, so the app can back it with whatever it stores HealthKit-derived data in (the Store
/// package's health cache) and tests can use `InMemoryDriftReportCache`. Implementations hold HealthKit-derived
/// data: device-only, never synced.
public protocol DriftReportCaching: Sendable {
    /// The report kept for a workout, if it was produced by `algorithmVersion`; `nil` otherwise.
    func cachedReport(workoutID: UUID, algorithmVersion: Int) async throws -> DriftReport?
    /// Keeps a report, replacing any kept for the same workout.
    func store(_ report: DriftReport, algorithmVersion: Int) async throws
}

/// A cache that keeps reports in memory for the life of the process. The default for `DriftService`.
public actor InMemoryDriftReportCache: DriftReportCaching {
    private var entries: [UUID: (report: DriftReport, algorithmVersion: Int)] = [:]

    /// Creates an empty cache.
    public init() {}

    /// The report kept for a workout when its version matches.
    public func cachedReport(workoutID: UUID, algorithmVersion: Int) -> DriftReport? {
        guard let entry = entries[workoutID], entry.algorithmVersion == algorithmVersion else { return nil }
        return entry.report
    }

    /// Keeps a report.
    public func store(_ report: DriftReport, algorithmVersion: Int) {
        entries[report.workout.id] = (report, algorithmVersion)
    }

    /// How many reports are kept.
    public var count: Int { entries.count }

    /// Forgets everything.
    public func removeAll() {
        entries.removeAll()
    }
}
