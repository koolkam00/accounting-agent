import Core
import Foundation
import FormlineResources

/// What a `FixtureHealthDataSource` can be told to fail with.
public enum FixtureHealthError: Error, Equatable, Sendable {
    /// Health data does not exist on this (pretend) device.
    case unavailable
    /// A read failed (set through `FixtureHealthDataSource.readFailure`).
    case readFailed
}

/// A `HealthDataSource` that serves generated workouts: the simulator's stand-in for HealthKit, and the test
/// double for everything that reads workouts. Read-only, like the port it implements.
///
/// Like the HealthKit adapter it speaks canonical units: W1 cadence leaves it as steps per minute, worked out
/// from the stored step-count samples (each sample's count ÷ its duration). The raw step samples are available
/// through `stepCountSamples(in:)` for tests of the step-count conversion itself.
public struct FixtureHealthDataSource: HealthDataSource {
    /// The workouts served, oldest first.
    public let workouts: [SyntheticWorkout]
    /// What `isAvailable` reports. When false every read throws `FixtureHealthError.unavailable`.
    public let isAvailable: Bool
    /// When set, every read throws this error (to exercise failure paths).
    public var readFailure: FixtureHealthError?

    /// Serves the given workouts.
    public init(workouts: [SyntheticWorkout], isAvailable: Bool = true) {
        self.workouts = workouts.sorted { $0.summary.start < $1.summary.start }
        self.isAvailable = isAvailable
    }

    /// Serves the workouts of a fixture file, with start times placed relative to `anchor`.
    public init(file: WorkoutFixtureFile, anchoredAt anchor: Date, isAvailable: Bool = true) {
        self.init(workouts: file.workouts(anchoredAt: anchor), isAvailable: isAvailable)
    }

    /// Serves the workouts of a fixture file given as JSON.
    public init(json: Data, anchoredAt anchor: Date) throws {
        self.init(file: try WorkoutFixtureFile.decode(json), anchoredAt: anchor)
    }

    /// The bundled demo month (`Resources/Fixtures/demo-workouts.json`). Pass the start of today as `anchor`
    /// and the newest workout is yesterday morning's half marathon.
    public static func demo(anchoredAt anchor: Date) throws -> FixtureHealthDataSource {
        FixtureHealthDataSource(file: try DemoWorkouts.load(), anchoredAt: anchor)
    }

    /// The generated workout behind a summary.
    public func workout(id: UUID) -> SyntheticWorkout? {
        workouts.first { $0.summary.id == id }
    }

    /// The raw step-count samples of a workout, as HealthKit would hold them.
    public func stepCountSamples(in workout: WorkoutSummary) -> [SyntheticStepCountSample] {
        self.workout(id: workout.id)?.stepCounts ?? []
    }

    // MARK: - HealthDataSource

    /// Nothing to ask for: fixtures need no permission.
    public func requestReadAccess() async throws {
        try check()
    }

    /// Workouts that start within `start ... end`, oldest first.
    public func runningWorkouts(from start: Date, to end: Date) async throws -> [WorkoutSummary] {
        try check()
        return workouts.map(\.summary).filter { $0.start >= start && $0.start <= end }
    }

    /// Samples of a Watch metric in its canonical unit; empty for an unknown workout or a metric that was not recorded.
    public func samples(for metric: MetricID, in workout: WorkoutSummary) async throws -> [TimedSample] {
        try check()
        return self.workout(id: workout.id)?.samples(for: metric) ?? []
    }

    /// Grade from the route; empty when the workout has none.
    public func gradeSamples(in workout: WorkoutSummary) async throws -> [TimedSample] {
        try check()
        return self.workout(id: workout.id)?.grade ?? []
    }

    private func check() throws {
        guard isAvailable else { throw FixtureHealthError.unavailable }
        if let readFailure { throw readFailure }
    }
}
