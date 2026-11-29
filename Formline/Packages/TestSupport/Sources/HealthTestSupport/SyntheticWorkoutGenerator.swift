import Core
import Foundation

/// Generates running workouts with KNOWN truth for the Form Drift tests and for simulator mode.
///
/// Every Watch metric is built as `β0 + β1·speed + β2·grade + β3·t + noise` (plus optional outliers and missing
/// stretches), so a test can plant a drift and check that the analysis finds it. Cadence is delivered the way
/// HealthKit delivers it: as step-count samples.
///
/// Generation is deterministic and uses only exact arithmetic and `SeededGenerator`, so a configuration yields
/// bit-identical samples on every platform.
public struct SyntheticWorkoutGenerator: Sendable {
    /// The configuration this generator runs.
    public let config: SyntheticWorkoutConfig

    /// Creates a generator for one configuration.
    public init(config: SyntheticWorkoutConfig) {
        self.config = config
    }

    /// The workout.
    public func generate() throws -> SyntheticWorkout {
        try generateWithDetail().workout
    }

    /// The workout plus what only the generator knows (exact cadence, true speed, where the outliers landed).
    public func generateWithDetail() throws -> SyntheticWorkoutDetail {
        try validate()
        let timeline = try WorkoutTimeline.simulate(config)
        let duration = timeline.duration
        guard duration >= 60 else { throw SyntheticWorkoutError.invalidConfiguration("length: the workout lasts under a minute") }

        var onsetSeconds: TimeInterval?
        if let onsetKilometer = config.driftOnsetKilometer {
            guard let time = timeline.time(atDistance: onsetKilometer * 1000), time < duration - config.sampleInterval else {
                throw SyntheticWorkoutError.invalidConfiguration("driftOnsetKilometer: \(onsetKilometer) km is not inside the workout")
            }
            onsetSeconds = time
        }
        let builder = SeriesBuilder(config: config, timeline: timeline, onsetSeconds: onsetSeconds)

        var samples: [MetricID: [TimedSample]] = [:]
        var outlierCounts: [MetricID: Int] = [:]
        var missingStretches: [MetricID: [ClosedRange<TimeInterval>]] = [:]
        var drift: [MetricID: Double] = [:]
        var stepCounts: [SyntheticStepCountSample] = []
        var exactCadence: [TimedSample] = []
        for (index, metric) in SyntheticWorkoutConfig.modelledMetrics.enumerated() {
            guard let model = config.metrics[metric], model.isRecorded else { continue }
            drift[metric] = model.drift
            let stream = UInt64(10 + index)
            let gaps = builder.missingStretches(for: model, stream: stream)
            missingStretches[metric] = gaps
            if metric == .watchCadence {
                let steps = builder.stepCounts(model: model, gaps: gaps, stream: stream)
                stepCounts = steps.samples
                exactCadence = steps.exactCadence
                outlierCounts[metric] = steps.outlierCount
            } else {
                let series = builder.metricSeries(model: model, gaps: gaps, stream: stream)
                samples[metric] = series.samples
                outlierCounts[metric] = series.outlierCount
            }
        }
        let speed = builder.speedSeries()
        samples[.watchSpeed] = speed.measured

        let summary = WorkoutSummary(id: config.id ?? Self.identifier(seed: config.seed), start: config.start,
                                     end: config.start.addingTimeInterval(duration), distanceMeters: timeline.distance,
                                     kind: config.kind, shoeID: config.shoeID)
        let truth = SyntheticWorkoutTruth(drift: drift, driftOnsetKilometer: config.driftOnsetKilometer, driftOnsetSeconds: onsetSeconds)
        let workout = SyntheticWorkout(summary: summary, samples: samples, stepCounts: stepCounts, grade: builder.gradeSeries(), truth: truth)
        return SyntheticWorkoutDetail(workout: workout, models: config.metrics, exactCadence: exactCadence, trueSpeed: speed.exact,
                                      outlierCounts: outlierCounts, missingStretches: missingStretches)
    }

    // MARK: - Seeds and identifiers

    /// An independent seed for one random stream of a workout, so changing one metric's options never shifts
    /// the noise of another.
    static func streamSeed(_ seed: UInt64, stream: UInt64) -> UInt64 {
        seed ^ ((stream &+ 1) &* 0x9E37_79B9_7F4A_7C15)
    }

    /// A stable version-4-shaped UUID for a seed.
    public static func identifier(seed: UInt64) -> UUID {
        var generator = SeededGenerator(seed: streamSeed(seed, stream: 0))
        let high = generator.next()
        let low = generator.next()
        var bytes = [UInt8](repeating: 0, count: 16)
        for index in 0..<8 {
            bytes[index] = UInt8(truncatingIfNeeded: high >> UInt64(8 * index))
            bytes[8 + index] = UInt8(truncatingIfNeeded: low >> UInt64(8 * index))
        }
        bytes[6] = (bytes[6] & 0x0F) | 0x40
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    // MARK: - Validation

    private func validate() throws {
        func require(_ condition: Bool, _ message: String) throws {
            if !condition { throw SyntheticWorkoutError.invalidConfiguration(message) }
        }
        switch config.length {
        case .duration(let seconds): try require(seconds.isFinite && seconds >= 60, "length: duration must be at least 60 s")
        case .distance(let meters): try require(meters.isFinite && meters >= 200, "length: distance must be at least 200 m")
        }
        let range = config.speedProfile.speedRange
        try require(range.lowerBound.isFinite && range.upperBound.isFinite && range.lowerBound > 0, "speedProfile: speeds must be positive")
        try require(config.sampleInterval.isFinite && config.sampleInterval >= 1, "sampleInterval: must be at least 1 s")
        try require(config.gradeSampleInterval.isFinite && config.gradeSampleInterval >= 1, "gradeSampleInterval: must be at least 1 s")
        try require(config.stepSampleSeconds.lowerBound >= 1, "stepSampleSeconds: must be at least 1 s")
        try require(config.speedWander >= 0 && config.speedMeasurementNoise >= 0 && config.gradeNoise >= 0, "noise levels must not be negative")
        if let onset = config.driftOnsetKilometer { try require(onset.isFinite && onset > 0, "driftOnsetKilometer: must be positive") }
        for (metric, model) in config.metrics {
            try require(SyntheticWorkoutConfig.modelledMetrics.contains(metric), "metrics: \(metric.rawValue) is not a modelled metric")
            try require(model.noise.isFinite && model.noise >= 0, "metrics[\(metric.rawValue)].noise must not be negative")
            try require((0..<1).contains(model.noiseCorrelation), "metrics[\(metric.rawValue)].noiseCorrelation must be in 0 ..< 1")
            if let outliers = model.outliers {
                try require((0...1).contains(outliers.rate), "metrics[\(metric.rawValue)].outliers.rate must be in 0 ... 1")
            }
            if let missing = model.missing {
                try require(missing.stretchCount >= 0 && missing.stretchSeconds >= 0, "metrics[\(metric.rawValue)].missing must not be negative")
            }
        }
    }
}
