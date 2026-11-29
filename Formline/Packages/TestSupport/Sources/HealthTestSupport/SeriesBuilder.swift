import Core
import Foundation

/// Cuts the sampled series of one workout out of its timeline.
///
/// Every sample draws the same number of random values whatever options are set, so switching outliers or
/// missing stretches on changes only the samples they touch — the rest of the series stays identical.
struct SeriesBuilder {
    let config: SyntheticWorkoutConfig
    let timeline: WorkoutTimeline
    /// Seconds from the start at which the planted drift begins; `nil` = from the first second.
    let onsetSeconds: TimeInterval?

    private var duration: TimeInterval { timeline.duration }

    /// The planted time term at `time`: a straight line from the start, or flat until the onset and then a
    /// straight line, reaching `drift` at the finish either way.
    func driftTerm(_ drift: Double, at time: TimeInterval) -> Double {
        guard let onsetSeconds else { return drift * time / duration }
        guard time > onsetSeconds, duration > onsetSeconds else { return 0 }
        return drift * (time - onsetSeconds) / (duration - onsetSeconds)
    }

    private func generator(stream: UInt64) -> SeededGenerator {
        SeededGenerator(seed: SyntheticWorkoutGenerator.streamSeed(config.seed, stream: stream))
    }

    // MARK: - Missing stretches

    /// Seeded random stretches inside the middle 80 % of the workout.
    func missingStretches(for model: WatchMetricModel, stream: UInt64) -> [ClosedRange<TimeInterval>] {
        guard let missing = model.missing, missing.stretchCount > 0, missing.stretchSeconds > 0 else { return [] }
        var random = generator(stream: stream &+ 100)
        let earliest = 0.1 * duration
        let latest = max(earliest, 0.9 * duration - missing.stretchSeconds)
        var stretches: [ClosedRange<TimeInterval>] = []
        for _ in 0..<missing.stretchCount {
            let start = earliest + (latest - earliest) * random.nextUniform()
            stretches.append(start...(start + missing.stretchSeconds))
        }
        return stretches.sorted { $0.lowerBound < $1.lowerBound }
    }

    private func isMissing(_ time: TimeInterval, _ gaps: [ClosedRange<TimeInterval>]) -> Bool {
        gaps.contains { $0.contains(time) }
    }

    // MARK: - Noise

    /// One noise value per call: AR(1) with the model's standard deviation, plus an optional outlier.
    private struct NoiseSource {
        let model: WatchMetricModel
        let duration: TimeInterval
        var random: SeededGenerator
        var state: Double?
        var outlierCount = 0

        mutating func next(at time: TimeInterval) -> Double {
            let shock = random.nextGaussian() * model.noise
            let outlierDraw = random.nextUniform()
            let signDraw = random.nextUniform()
            let correlation = model.noiseCorrelation
            let value: Double
            if let previous = state {
                value = correlation * previous + (1 - correlation * correlation).squareRoot() * shock
            } else {
                value = shock
            }
            state = value
            guard let outliers = model.outliers, outliers.window.contains(time / duration), outlierDraw < outliers.rate else { return value }
            outlierCount += 1
            let sign: Double = outliers.randomSign && signDraw < 0.5 ? -1 : 1
            return value + sign * outliers.magnitude
        }
    }

    // MARK: - Metric series

    /// One sample per `sampleInterval`, at the interval's midpoint, from the mean speed and grade of the interval.
    func metricSeries(model: WatchMetricModel, gaps: [ClosedRange<TimeInterval>], stream: UInt64) -> (samples: [TimedSample], outlierCount: Int) {
        var noise = NoiseSource(model: model, duration: duration, random: generator(stream: stream))
        let interval = config.sampleInterval
        let count = Int((duration / interval).rounded(.down))
        var samples: [TimedSample] = []
        samples.reserveCapacity(count)
        for index in 0..<count {
            let start = Double(index) * interval
            let time = start + interval / 2
            let speed = timeline.meanSpeed(from: start, to: start + interval)
            let grade = timeline.meanGrade(from: start, to: start + interval)
            let value = model.baseline(speed: speed, grade: grade) + driftTerm(model.drift, at: time) + noise.next(at: time)
            if !isMissing(time, gaps) { samples.append(TimedSample(t: time, value: value)) }
        }
        return (samples, noise.outlierCount)
    }

    /// Reported speed (true mean speed of each interval plus measurement noise) and the true speed behind it.
    func speedSeries() -> (measured: [TimedSample], exact: [TimedSample]) {
        var random = generator(stream: 2)
        let interval = config.sampleInterval
        let count = Int((duration / interval).rounded(.down))
        var measured: [TimedSample] = []
        var exact: [TimedSample] = []
        measured.reserveCapacity(count)
        exact.reserveCapacity(count)
        for index in 0..<count {
            let start = Double(index) * interval
            let time = start + interval / 2
            let speed = timeline.meanSpeed(from: start, to: start + interval)
            exact.append(TimedSample(t: time, value: speed))
            measured.append(TimedSample(t: time, value: max(0, speed + random.nextGaussian() * config.speedMeasurementNoise)))
        }
        return (measured, exact)
    }

    /// Grade from the route; empty when the terrain has no route.
    func gradeSeries() -> [TimedSample] {
        guard config.terrain.hasRoute else { return [] }
        var random = generator(stream: 3)
        let interval = config.gradeSampleInterval
        let count = Int((duration / interval).rounded(.down))
        var samples: [TimedSample] = []
        samples.reserveCapacity(count)
        for index in 0..<count {
            let start = Double(index) * interval
            let grade = timeline.meanGrade(from: start, to: start + interval)
            samples.append(TimedSample(t: start + interval / 2, value: grade + random.nextGaussian() * config.gradeNoise))
        }
        return samples
    }

    // MARK: - Step counts

    /// Cadence delivered as HealthKit delivers it: back-to-back step-count samples of varying length with whole
    /// numbers of steps. The fraction of a step left over is carried into the next sample, so no step is lost.
    func stepCounts(model: WatchMetricModel, gaps: [ClosedRange<TimeInterval>], stream: UInt64)
        -> (samples: [SyntheticStepCountSample], exactCadence: [TimedSample], outlierCount: Int) {
        var noise = NoiseSource(model: model, duration: duration, random: generator(stream: stream))
        var lengths = generator(stream: stream &+ 200)
        let shortest = config.stepSampleSeconds.lowerBound
        let choices = config.stepSampleSeconds.upperBound - shortest + 1
        let total = timeline.speed.count
        var samples: [SyntheticStepCountSample] = []
        var exactCadence: [TimedSample] = []
        var position = 0
        var carry = 0.0
        while position < total {
            let length = shortest + RandomSampling.uniformIndex(below: choices, using: &lengths)
            let end = min(total, position + length)
            let start = Double(position)
            let finish = Double(end)
            let time = (start + finish) / 2
            let speed = timeline.meanSpeed(from: start, to: finish)
            let grade = timeline.meanGrade(from: start, to: finish)
            let cadence = max(0, model.baseline(speed: speed, grade: grade) + driftTerm(model.drift, at: time) + noise.next(at: time))
            carry += cadence * (finish - start) / 60
            let whole = carry.rounded(.down)
            carry -= whole
            if !isMissing(time, gaps) {
                samples.append(SyntheticStepCountSample(start: start, end: finish, steps: whole))
                exactCadence.append(TimedSample(t: time, value: cadence))
            }
            position = end
        }
        return (samples, exactCadence, noise.outlierCount)
    }
}
