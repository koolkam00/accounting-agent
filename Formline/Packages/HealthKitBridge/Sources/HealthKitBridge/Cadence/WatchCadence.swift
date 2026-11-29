import Core
import Foundation

/// W1: cadence from `stepCount` samples ("`stepCount` samples over the workout ÷ time", spec §4.5).
///
/// Step samples arrive with uneven lengths and whole-number counts, and the iPhone in a pocket may have counted
/// the same steps as the Watch. `series(from:workoutDuration:)` therefore
/// 1. keeps ONE source — the Watch when there is one, otherwise the source that covers the most time;
/// 2. spreads each sample's steps evenly over its interval and collects them in windows of `windowSeconds`;
/// 3. reports `steps ÷ covered time × 60` for each window that is at least `minimumCoverage` covered,
///    as one sample at the window's centre. Windows with less coverage give no sample: a gap stays a gap.
public struct WatchCadence: Sendable, Equatable {
    /// Width of the windows cadence is reported for. Wider windows smooth the ±1-step rounding of the counts.
    public var windowSeconds: TimeInterval
    /// Share of a window that step samples must cover for it to be reported (0…1).
    public var minimumCoverage: Double

    /// Creates a converter. Defaults: 10 s windows, at least 80 % covered.
    public init(windowSeconds: TimeInterval = 10, minimumCoverage: Double = 0.8) {
        self.windowSeconds = windowSeconds
        self.minimumCoverage = minimumCoverage
    }

    /// The samples of the one source cadence is computed from: every Watch sample when any exists; otherwise the
    /// samples of the source with the most covered time (ties: the smaller `sourceID`, so the choice is stable).
    public func selectSource(_ samples: [StepCountSample]) -> [StepCountSample] {
        let valid = samples.filter { $0.start.isFinite && $0.end.isFinite && $0.steps.isFinite && $0.end > $0.start && $0.steps >= 0 }
        let fromWatch = valid.filter(\.isFromWatch)
        if !fromWatch.isEmpty { return fromWatch }
        var coverage: [String: TimeInterval] = [:]
        for sample in valid { coverage[sample.sourceID ?? "", default: 0] += sample.duration }
        guard let best = coverage.max(by: { ($0.value, $1.key) < ($1.value, $0.key) })?.key else { return [] }
        return valid.filter { ($0.sourceID ?? "") == best }
    }

    /// Cadence in steps per minute across the workout, ascending in time (seconds from workout start).
    public func series(from samples: [StepCountSample], workoutDuration: TimeInterval) -> [TimedSample] {
        guard windowSeconds > 0, windowSeconds.isFinite, workoutDuration > 0, workoutDuration.isFinite else { return [] }
        let windowCount = Int((workoutDuration / windowSeconds).rounded(.up))
        guard windowCount > 0, windowCount <= 2_000_000 else { return [] }
        var steps = [Double](repeating: 0, count: windowCount)
        var covered = [Double](repeating: 0, count: windowCount)
        for sample in selectSource(samples) {
            let start = max(0, sample.start)
            let end = min(workoutDuration, sample.end)
            guard end > start else { continue }
            let rate = sample.steps / sample.duration            // steps per second, assumed even within the sample
            var window = min(windowCount - 1, Int((start / windowSeconds).rounded(.down)))
            while window < windowCount {
                let windowStart = Double(window) * windowSeconds
                let overlap = min(end, windowStart + windowSeconds) - max(start, windowStart)
                if overlap <= 0 { break }
                steps[window] += rate * overlap
                covered[window] += overlap
                window += 1
            }
        }
        var result: [TimedSample] = []
        result.reserveCapacity(windowCount)
        for window in 0..<windowCount {
            let windowStart = Double(window) * windowSeconds
            let length = min(windowSeconds, workoutDuration - windowStart)
            guard length > 0, covered[window] >= minimumCoverage * length, covered[window] > 0 else { continue }
            result.append(TimedSample(t: windowStart + length / 2, value: steps[window] / covered[window] * 60))
        }
        return result
    }

    /// Whole-workout cadence: the selected source's steps ÷ the time its samples cover × 60.
    /// `nil` when there are no usable samples.
    public func averageCadence(from samples: [StepCountSample], workoutDuration: TimeInterval) -> Double? {
        var steps = 0.0
        var covered = 0.0
        for sample in selectSource(samples) {
            let start = max(0, sample.start)
            let end = min(workoutDuration, sample.end)
            guard end > start else { continue }
            steps += sample.steps * (end - start) / sample.duration
            covered += end - start
        }
        return covered > 0 ? steps / covered * 60 : nil
    }
}
