import Core
import Foundation

/// A uniform time grid over one stretch of frames. Savitzky–Golay needs evenly spaced samples; real tracks have
/// dropped frames and missing joints, so every signal is resampled onto this grid first.
struct PassTimeline: Sendable, Equatable {
    let start: TimeInterval
    let dt: Double
    let count: Int

    /// - Parameter frames: the frames of one pass, ascending in time.
    init?(frames: ArraySlice<PoseFrame>, nominalFPS: Double) {
        guard let first = frames.first, let last = frames.last, last.timestamp > first.timestamp else { return nil }
        var intervals: [Double] = []
        intervals.reserveCapacity(frames.count)
        var previous = first.timestamp
        for frame in frames.dropFirst() {
            let interval = frame.timestamp - previous
            if interval > 0 { intervals.append(interval) }
            previous = frame.timestamp
        }
        // The median interval ignores dropped frames; the nominal rate is the fallback for degenerate timestamps.
        var spacing = Stats.median(intervals) ?? 0
        if !(spacing.isFinite && spacing > 0) { spacing = nominalFPS > 0 ? 1 / nominalFPS : 0 }
        guard spacing > 0 else { return nil }
        start = first.timestamp
        dt = spacing
        count = Int(((last.timestamp - first.timestamp) / spacing).rounded()) + 1
    }

    var fps: Double { 1 / dt }
    func time(_ sample: Int) -> TimeInterval { start + Double(sample) * dt }
}

/// One measured position of a keypoint.
struct TimedPoint: Sendable, Equatable {
    var time: TimeInterval
    var position: Vector2
}

/// A keypoint resampled onto a `PassTimeline`.
struct ResampledPoints: Sendable, Equatable {
    var positions: [Vector2]
    /// False where no measurement brackets the sample closely enough.
    var isValid: [Bool]

    /// Linear interpolation between the measurements either side of each grid time. A sample is valid when it
    /// coincides with a measurement or lies in a gap no longer than `maximumGap`.
    static func resample(_ points: [TimedPoint], onto timeline: PassTimeline, maximumGap: TimeInterval) -> ResampledPoints {
        var positions = [Vector2](repeating: .zero, count: timeline.count)
        var isValid = [Bool](repeating: false, count: timeline.count)
        guard !points.isEmpty else { return ResampledPoints(positions: positions, isValid: isValid) }
        let tolerance = timeline.dt * 1e-3
        var cursor = 0
        for sample in 0..<timeline.count {
            let time = timeline.time(sample)
            while cursor + 1 < points.count, points[cursor + 1].time <= time + tolerance { cursor += 1 }
            let before = points[cursor]
            if abs(before.time - time) <= tolerance {
                positions[sample] = before.position
                isValid[sample] = true
            } else if before.time < time, cursor + 1 < points.count {
                let after = points[cursor + 1]
                let gap = after.time - before.time
                guard gap > 0, gap <= maximumGap else { continue }
                let fraction = (time - before.time) / gap
                positions[sample] = before.position + (after.position - before.position) * fraction
                isValid[sample] = true
            }
        }
        return ResampledPoints(positions: positions, isValid: isValid)
    }
}

extension Array where Element == Bool {
    /// Maximal runs of `true`, as half-open sample ranges.
    var trueRuns: [Range<Int>] {
        var runs: [Range<Int>] = []
        var runStart: Int?
        for (index, value) in enumerated() {
            if value {
                if runStart == nil { runStart = index }
            } else if let begin = runStart {
                runs.append(begin..<index)
                runStart = nil
            }
        }
        if let begin = runStart { runs.append(begin..<count) }
        return runs
    }
}
