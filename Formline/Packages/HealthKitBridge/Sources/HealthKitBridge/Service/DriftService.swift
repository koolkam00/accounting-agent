import Core
import Foundation

/// The one place the app asks for Watch-data results: recent runs, the Form Drift report of a run (with
/// "typical for you" from the runner's earlier similar runs, and the race report for ≥ 21.1 km), and
/// Fresh-vs-Tired.
///
/// Works over any `HealthDataSource` — HealthKit on a device, fixtures in the simulator — and only ever reads.
/// Finished reports go through the injected `DriftReportCaching`; nothing here touches the network or iCloud.
public actor DriftService {
    private let source: any HealthDataSource
    private let cache: any DriftReportCaching
    private let flags: FeatureFlags
    private let clock: any DateProviding
    private let configuration: DriftServiceConfiguration
    /// Point estimates of history runs worked out in this session (they carry no interval, so they are not cached as reports).
    private var historyEstimates: [UUID: DriftReport] = [:]
    /// Reports being built right now, so two requests for the same workout share one analysis.
    private var inFlight: [UUID: Task<DriftReport, any Error>] = [:]

    /// Creates a service.
    /// - Parameters:
    ///   - source: where workouts come from.
    ///   - cache: where finished reports are kept.
    ///   - flags: feature-flag snapshot (`treadmillDriftAnalysis`).
    ///   - clock: "now" for `recentRuns()`.
    public init(source: any HealthDataSource, cache: any DriftReportCaching = InMemoryDriftReportCache(), flags: FeatureFlags = .defaults,
                clock: any DateProviding, configuration: DriftServiceConfiguration = DriftServiceConfiguration()) {
        self.source = source
        self.cache = cache
        self.flags = flags
        self.clock = clock
        self.configuration = configuration
    }

    /// False where Health data does not exist.
    public nonisolated var isHealthDataAvailable: Bool { source.isAvailable }

    /// Asks for READ access to the types Formline uses. There is no write access to ask for.
    public func requestReadAccess() async throws {
        guard source.isAvailable else { throw DriftServiceError.healthDataUnavailable }
        try await source.requestReadAccess()
    }

    /// Running workouts of the last `days` days (default: the configured 30), newest first.
    public func recentRuns(days: Double? = nil) async throws -> [WorkoutSummary] {
        guard source.isAvailable else { throw DriftServiceError.healthDataUnavailable }
        let now = clock.now()
        let window = max(0, days ?? configuration.recentDays) * 86_400
        let workouts = try await source.runningWorkouts(from: now.addingTimeInterval(-window), to: now)
        return workouts.sorted { ($0.start, $0.id.uuidString) > ($1.start, $1.id.uuidString) }
    }

    /// The Form Drift report of a workout: one estimate per Watch metric with its interval, the runner's
    /// typical drift on earlier similar runs, and — for workouts of at least 21.1 km — where drift began.
    public func report(for workout: WorkoutSummary) async throws -> DriftReport {
        guard source.isAvailable else { throw DriftServiceError.healthDataUnavailable }
        if let running = inFlight[workout.id] { return try await running.value }
        let task = Task { try await self.buildReport(for: workout) }
        inFlight[workout.id] = task
        defer { inFlight[workout.id] = nil }
        return try await task.value
    }

    /// Fresh-vs-Tired for a workout: the first part against the last part, per metric, at the same pace.
    public func freshVsTired(for workout: WorkoutSummary) async throws -> FreshVsTiredReport {
        guard source.isAvailable else { throw DriftServiceError.healthDataUnavailable }
        let series = try await series(for: workout, metrics: DriftAnalyzer.driftMetrics)
        let analyzer = FreshVsTiredAnalyzer(configuration: configuration.freshVsTired, drift: configuration.drift, flags: flags)
        return await Self.offActor { analyzer.report(workout: workout, series: series) }
    }

    /// Everything read for one workout: speed, the given metrics and grade.
    public func series(for workout: WorkoutSummary, metrics: [MetricID] = DriftAnalyzer.driftMetrics) async throws -> WorkoutSeries {
        var samples: [MetricID: [TimedSample]] = [:]
        for metric in [MetricID.watchSpeed] + metrics where samples[metric] == nil {
            samples[metric] = try await source.samples(for: metric, in: workout)
        }
        return WorkoutSeries(samples: samples, grade: try await source.gradeSamples(in: workout))
    }

    // MARK: - Building a report

    private func buildReport(for workout: WorkoutSummary) async throws -> DriftReport {
        if let cached = try await cache.cachedReport(workoutID: workout.id, algorithmVersion: DriftAnalyzer.algorithmVersion),
           Self.describesSameWorkout(cached.workout, workout) {
            var report = cached
            report.workout = workout            // the shoe tag may have changed; nothing in the analysis depends on it
            return report
        }
        if isBlockedTreadmillRun(workout) {
            // No samples are read for a run the analysis will not look at, and the answer is not cached:
            // it has to change the moment the flag does.
            return DriftAnalyzer(configuration: configuration.drift, flags: flags).report(workout: workout, series: WorkoutSeries())
        }
        let series = try await series(for: workout)
        let analyzer = DriftAnalyzer(configuration: configuration.drift, flags: flags)
        let raceBuilder = RaceReportBuilder(configuration: configuration.race, drift: configuration.drift, flags: flags)
        let measured = await Self.offActor { raceBuilder.raceReport(from: analyzer.report(workout: workout, series: series), series: series) }
        let history = try await similarRunReports(for: workout)
        let report = configuration.similarRuns.applyingTypicalDrift(to: measured, history: history)
        try await cache.store(report, algorithmVersion: DriftAnalyzer.algorithmVersion)
        return report
    }

    /// Reports (point estimates are enough) for the earlier runs that count as similar to `workout`.
    private func similarRunReports(for workout: WorkoutSummary) async throws -> [DriftReport] {
        let selector = configuration.similarRuns
        let earliest = selector.lookbackDays.map { workout.start.addingTimeInterval(-$0 * 86_400) } ?? Date.distantPast
        let history = try await source.runningWorkouts(from: earliest, to: workout.start)
        let analyzer = DriftAnalyzer(configuration: configuration.drift.pointEstimatesOnly, flags: flags)
        var reports: [DriftReport] = []
        for run in selector.similarRuns(to: workout, in: history) where !isBlockedTreadmillRun(run) {
            if let cached = try await cache.cachedReport(workoutID: run.id, algorithmVersion: DriftAnalyzer.algorithmVersion),
               Self.describesSameWorkout(cached.workout, run) {
                reports.append(cached)
            } else if let known = historyEstimates[run.id], Self.describesSameWorkout(known.workout, run) {
                reports.append(known)
            } else {
                let series = try await series(for: run)
                let report = await Self.offActor { analyzer.report(workout: run, series: series) }
                historyEstimates[run.id] = report
                reports.append(report)
            }
        }
        return reports
    }

    private func isBlockedTreadmillRun(_ workout: WorkoutSummary) -> Bool {
        workout.kind == .treadmillRun && !flags.isEnabled(.treadmillDriftAnalysis)
    }

    /// A kept report is reused only for the same workout facts the analysis depends on.
    private static func describesSameWorkout(_ lhs: WorkoutSummary, _ rhs: WorkoutSummary) -> Bool {
        lhs.id == rhs.id && lhs.kind == rhs.kind && lhs.start == rhs.start && lhs.end == rhs.end && lhs.distanceMeters == rhs.distanceMeters
    }

    /// Runs the number-crunching away from the actor, so the service keeps answering while a report is fitted.
    private nonisolated static func offActor<Value: Sendable>(_ work: @Sendable () -> Value) async -> Value {
        work()
    }
}
