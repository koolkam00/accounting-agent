import Core
import Foundation

/// One quantity of one pass (a joint angle, the hip height, …) on a uniform time grid.
///
/// The grid spacing is the median spacing of the pass's frame timestamps, so a dropped frame is a hole in the
/// grid rather than a shift of everything after it. Short holes are bridged by linear interpolation (and marked
/// as not measured); longer ones split the curve, and each piece is filtered on its own.
struct SampledCurve: Sendable, Equatable {
    /// Holes up to this long are bridged.
    static let maximumBridgedGapSeconds = 0.05

    let startTime: TimeInterval
    /// Seconds between grid samples.
    let interval: TimeInterval
    private(set) var values: [Double?]
    /// False where the value was bridged across a hole.
    private(set) var measured: [Bool]

    var isEmpty: Bool { values.isEmpty }

    /// - Parameters:
    ///   - times: frame timestamps, ascending.
    ///   - samples: the quantity at each timestamp; `nil` where it could not be computed.
    ///   - nominalFPS: only used for the spacing when there are fewer than two frames.
    init(times: [TimeInterval], samples: [Double?], nominalFPS: Double) {
        guard let first = times.first, let last = times.last, times.count == samples.count else {
            startTime = 0
            interval = nominalFPS > 0 ? 1 / nominalFPS : 1
            values = []
            measured = []
            return
        }
        var gaps: [Double] = []
        gaps.reserveCapacity(times.count)
        for index in 1..<max(1, times.count) where times[index] > times[index - 1] {
            gaps.append(times[index] - times[index - 1])
        }
        let fallback = nominalFPS > 0 ? 1 / nominalFPS : 1
        let spacing = Stats.median(gaps) ?? fallback
        startTime = first
        interval = spacing > 0 ? spacing : fallback
        let count = max(1, Int(((last - first) / interval).rounded()) + 1)
        var grid = [Double?](repeating: nil, count: count)
        for (time, sample) in zip(times, samples) {
            guard let sample, sample.isFinite else { continue }
            let slot = min(count - 1, max(0, Int(((time - first) / interval).rounded())))
            grid[slot] = sample
        }
        var isMeasured = grid.map { $0 != nil }
        Self.bridgeShortGaps(&grid, maximumSlots: Int((Self.maximumBridgedGapSeconds / interval).rounded(.down)))
        for index in isMeasured.indices where grid[index] == nil { isMeasured[index] = false }
        values = grid
        measured = isMeasured
    }

    private static func bridgeShortGaps(_ grid: inout [Double?], maximumSlots: Int) {
        var previous: Int?
        for index in grid.indices {
            guard let value = grid[index] else { continue }
            if let start = previous, index - start > 1, index - start - 1 <= maximumSlots, let startValue = grid[start] {
                for hole in (start + 1)..<index {
                    let t = Double(hole - start) / Double(index - start)
                    grid[hole] = startValue + t * (value - startValue)
                }
            }
            previous = index
        }
    }

    // MARK: - Filtering

    /// Zero-phase Butterworth low-pass of every unbroken stretch. Stretches too short to pad are left as they are
    /// (`SignalProcessing.butterworthLowPassFiltFilt` returns them unchanged).
    func lowPassed(designCutoffHz: Double, order: Int) -> SampledCurve {
        guard interval > 0 else { return self }
        var copy = self
        var index = 0
        while index < values.count {
            guard values[index] != nil else {
                index += 1
                continue
            }
            var end = index
            var stretch: [Double] = []
            while end < values.count, let value = values[end] {
                stretch.append(value)
                end += 1
            }
            let filtered = SignalProcessing.butterworthLowPassFiltFilt(stretch, cutoffHz: designCutoffHz, sampleRateHz: 1 / interval, order: order)
            for offset in filtered.indices { copy.values[index + offset] = filtered[offset] }
            index = end
        }
        return copy
    }

    /// Subtracts `slope · (t − startTime)` from every sample (removes a linear drift).
    func detrended(slopePerSecond slope: Double) -> SampledCurve {
        guard slope.isFinite, slope != 0 else { return self }
        var copy = self
        for index in values.indices {
            if let value = values[index] { copy.values[index] = value - slope * Double(index) * interval }
        }
        return copy
    }

    // MARK: - Reading

    /// Grid position of a time; times up to half a sample outside the curve are pulled to its ends.
    private func gridPosition(of time: TimeInterval) -> Double? {
        guard !values.isEmpty, interval > 0, time.isFinite else { return nil }
        let position = (time - startTime) / interval
        let last = Double(values.count - 1)
        guard position >= -0.5, position <= last + 0.5 else { return nil }
        return min(last, max(0, position))
    }

    /// The quantity at an exact time, linearly interpolated between the two neighbouring samples.
    /// `nil` when a neighbour is missing, or when both neighbours were only bridged across a hole.
    func value(at time: TimeInterval) -> Double? {
        guard let position = gridPosition(of: time) else { return nil }
        let lower = Int(position.rounded(.down))
        let fraction = position - Double(lower)
        guard let lowerValue = values[lower] else { return nil }
        if fraction < 1e-9 || lower + 1 >= values.count {
            return measured[lower] ? lowerValue : nil
        }
        guard let upperValue = values[lower + 1], measured[lower] || measured[lower + 1] else { return nil }
        return lowerValue + fraction * (upperValue - lowerValue)
    }

    /// The curve between two times as a polyline: the interpolated end points and every grid sample in between.
    /// `nil` when any of it is missing.
    func polyline(from start: TimeInterval, to end: TimeInterval) -> [(time: TimeInterval, value: Double)]? {
        guard end >= start, let first = value(at: start), let last = value(at: end),
              let startPosition = gridPosition(of: start), let endPosition = gridPosition(of: end) else { return nil }
        var points: [(time: TimeInterval, value: Double)] = [(start, first)]
        let firstInterior = Int(startPosition.rounded(.down)) + 1
        let lastInterior = Int(endPosition.rounded(.up)) - 1
        if firstInterior <= lastInterior {
            for index in firstInterior...lastInterior {
                guard let value = values[index] else { return nil }
                points.append((startTime + Double(index) * interval, value))
            }
        }
        points.append((end, last))
        return points
    }

    func maximum(from start: TimeInterval, to end: TimeInterval) -> Double? {
        polyline(from: start, to: end)?.map(\.value).max()
    }

    func minimum(from start: TimeInterval, to end: TimeInterval) -> Double? {
        polyline(from: start, to: end)?.map(\.value).min()
    }

    /// Time-weighted mean (trapezoid rule) between two times.
    func mean(from start: TimeInterval, to end: TimeInterval) -> Double? {
        guard let points = polyline(from: start, to: end) else { return nil }
        guard end > start else { return points.first?.value }
        var area = 0.0
        for index in 1..<points.count {
            area += (points[index].value + points[index - 1].value) / 2 * (points[index].time - points[index - 1].time)
        }
        return area / (end - start)
    }
}
