import Core
import Foundation

/// The JSON form of a set of synthetic workouts (`Resources/Fixtures/demo-workouts.json`).
///
/// Built for size: a series on a regular time grid is stored as a start, an interval and a list of values
/// (`null` where a sample is missing) instead of one object per sample, and values are rounded to the precision
/// a Watch reports. Start times are stored relative to an anchor, so the workouts can be replayed as "the last
/// month" on any day.
public struct WorkoutFixtureFile: Codable, Sendable, Equatable {
    /// Version written by this code.
    public static let currentFormatVersion = 1
    /// Decimals kept for grade values (0.001 = a tenth of a percent).
    public static let gradeDecimals = 3

    /// Format version of the file.
    public var formatVersion: Int
    /// The workouts, oldest first.
    public var workouts: [Entry]

    /// Decimals kept for a metric's values: the resolution Apple Watch reports (whole ms, cm, W, bpm; 0.1 cm
    /// of bounce; 0.01 m/s of speed).
    public static func decimals(for metric: MetricID) -> Int {
        switch metric {
        case .watchVerticalOscillation: 1
        case .watchSpeed: 2
        default: 0
        }
    }

    /// One workout.
    public struct Entry: Codable, Sendable, Equatable, Identifiable {
        /// Workout id.
        public var id: UUID
        /// Start, in seconds relative to the anchor (negative = before it).
        public var startOffsetSeconds: TimeInterval
        /// End − start.
        public var durationSeconds: TimeInterval
        /// Distance covered, whole metres.
        public var distanceMeters: Double?
        /// Outdoor run, treadmill run or race.
        public var kind: WorkoutKind
        /// Shoe tag, when the workout has one.
        public var shoeID: UUID?
        /// W2–W6 and W5 speed. A metric that was not recorded is absent.
        public var series: [MetricID: Series]
        /// Step-count samples; absent when none were recorded.
        public var steps: StepSeries?
        /// Grade from the route; absent when the workout has no route.
        public var grade: Series?
        /// What was planted.
        public var truth: SyntheticWorkoutTruth
    }

    /// Creates a file from workouts, storing start times relative to `anchor` and rounding values.
    public init(workouts: [SyntheticWorkout], anchor: Date) {
        formatVersion = Self.currentFormatVersion
        self.workouts = workouts.sorted { $0.summary.start < $1.summary.start }.map { workout in
            var series: [MetricID: Series] = [:]
            for (metric, samples) in workout.samples where !samples.isEmpty {
                series[metric] = Series(samples: samples, decimals: Self.decimals(for: metric))
            }
            return Entry(id: workout.summary.id,
                         startOffsetSeconds: workout.summary.start.timeIntervalSince(anchor),
                         durationSeconds: workout.summary.durationSeconds,
                         distanceMeters: workout.summary.distanceMeters.map { Series.rounded($0, decimals: 0) },
                         kind: workout.summary.kind, shoeID: workout.summary.shoeID, series: series,
                         steps: workout.stepCounts.isEmpty ? nil : StepSeries(samples: workout.stepCounts),
                         grade: workout.grade.isEmpty ? nil : Series(samples: workout.grade, decimals: Self.gradeDecimals),
                         truth: workout.truth)
        }
    }

    /// The workouts with their start times placed relative to `anchor` (pass the start of today to replay the
    /// file as the last few weeks).
    public func workouts(anchoredAt anchor: Date) -> [SyntheticWorkout] {
        workouts.map { entry in
            let start = anchor.addingTimeInterval(entry.startOffsetSeconds)
            let summary = WorkoutSummary(id: entry.id, start: start, end: start.addingTimeInterval(entry.durationSeconds),
                                         distanceMeters: entry.distanceMeters, kind: entry.kind, shoeID: entry.shoeID)
            return SyntheticWorkout(summary: summary, samples: entry.series.mapValues(\.samples), stepCounts: entry.steps?.samples ?? [],
                                    grade: entry.grade?.samples ?? [], truth: entry.truth)
        }
    }

    /// Canonical JSON: sorted keys, no extra whitespace.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    /// Reads a file, rejecting versions this code does not understand.
    public static func decode(_ data: Data) throws -> WorkoutFixtureFile {
        let file = try JSONDecoder().decode(WorkoutFixtureFile.self, from: data)
        guard file.formatVersion == currentFormatVersion else { throw WorkoutFixtureError.unsupportedFormatVersion(file.formatVersion) }
        return file
    }
}

/// Why a fixture could not be read.
public enum WorkoutFixtureError: Error, Equatable, Sendable {
    /// The file was written by a different format version.
    case unsupportedFormatVersion(Int)
}
