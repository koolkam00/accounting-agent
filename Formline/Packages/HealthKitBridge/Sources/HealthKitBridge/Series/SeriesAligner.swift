import Core
import Foundation

/// One observation of the drift model: a metric value with the speed (and grade) at the same time.
public struct AlignedRow: Sendable, Equatable {
    /// Seconds from workout start: the mean time of the metric samples in this grid cell.
    public var t: TimeInterval
    /// The metric, canonical unit (mean of the samples in the cell).
    public var value: Double
    /// Running speed at `t`, m/s.
    public var speed: Double
    /// Grade at `t` as a fraction; `nil` when the route has nothing usable here (or there is no route).
    public var grade: Double?

    /// Creates a row.
    public init(t: TimeInterval, value: Double, speed: Double, grade: Double?) {
        self.t = t
        self.value = value
        self.speed = speed
        self.grade = grade
    }
}

/// Resamples speed, grade and a metric onto common times.
///
/// The Watch writes each series on its own clock, so the three never share timestamps. The aligner lays a
/// regular grid over the workout (cells of `gridSeconds`), averages the metric's samples in each cell, and
/// reads speed and grade for that cell: the mean of their samples in the same cell, or — when the cell has
/// none — a straight line between the nearest cells on either side, provided those are no more than
/// `maximumGapSeconds` apart. A cell with no metric sample, or with no speed within reach, gives no row;
/// nothing is extrapolated and the metric itself is never interpolated.
///
/// **Speed is averaged over a slightly wider window** (`speedWindowSeconds`, centred on the cell). Speed
/// samples are noisy, and noise in a regressor makes a straight-line fit under-correct for it; in a run that
/// speeds up or slows down steadily, the part of the pace effect left uncorrected would be reported as drift.
/// Averaging over about 30 s removes most of that noise while still following surges and intervals.
public struct SeriesAligner: Sendable, Equatable {
    /// Width of a grid cell in seconds.
    public var gridSeconds: TimeInterval
    /// Longest stretch without speed (or grade) samples that is bridged by interpolation.
    public var maximumGapSeconds: TimeInterval
    /// Width of the centred window speed is averaged over. Rounded to an odd number of cells; a value up to
    /// `gridSeconds` means "this cell only".
    public var speedWindowSeconds: TimeInterval

    /// Creates an aligner. Defaults: 10 s cells, gaps of up to 60 s bridged, speed averaged over 30 s.
    public init(gridSeconds: TimeInterval = 10, maximumGapSeconds: TimeInterval = 60, speedWindowSeconds: TimeInterval = 30) {
        self.gridSeconds = gridSeconds
        self.maximumGapSeconds = maximumGapSeconds
        self.speedWindowSeconds = speedWindowSeconds
    }

    /// Rows in ascending time order. Non-finite samples and samples before the workout start are ignored.
    public func align(metric: [TimedSample], speed: [TimedSample], grade: [TimedSample] = []) -> [AlignedRow] {
        guard gridSeconds > 0, gridSeconds.isFinite else { return [] }
        let metricCells = cells(metric)
        let speedCells = cells(speed, halfWindow: speedHalfWindow)
        guard !metricCells.isEmpty, !speedCells.isEmpty else { return [] }
        let gradeCells = cells(grade)
        var rows: [AlignedRow] = []
        rows.reserveCapacity(metricCells.count)
        var speedCursor = 0
        var gradeCursor = 0
        for cell in metricCells {
            guard let speedValue = value(in: speedCells, for: cell, cursor: &speedCursor) else { continue }
            let gradeValue = gradeCells.isEmpty ? nil : value(in: gradeCells, for: cell, cursor: &gradeCursor)
            rows.append(AlignedRow(t: cell.time, value: cell.value, speed: speedValue, grade: gradeValue))
        }
        return rows
    }

    // MARK: - Internals

    /// A grid cell that holds at least one sample: its index, and the mean time and value of its samples.
    private struct Cell {
        var index: Int
        var time: TimeInterval
        var value: Double
    }

    /// Longest workout the grid will index (about 11.5 days at 1 s cells); later samples are ignored.
    private static let maximumCellIndex = 1_000_000.0

    /// Cells on each side of a cell that its speed is averaged with.
    private var speedHalfWindow: Int {
        guard speedWindowSeconds.isFinite, speedWindowSeconds > gridSeconds else { return 0 }
        return min(1000, Int(((speedWindowSeconds / gridSeconds - 1) / 2).rounded()))
    }

    /// The occupied cells in ascending order. With `halfWindow > 0` each occupied cell's value is the mean of
    /// every sample in the cells `index − halfWindow ... index + halfWindow` (its time stays its own).
    private func cells(_ samples: [TimedSample], halfWindow: Int = 0) -> [Cell] {
        var sums: [Int: (time: Double, value: Double, count: Double)] = [:]
        for sample in samples where sample.t.isFinite && sample.value.isFinite && sample.t >= 0 {
            let position = (sample.t / gridSeconds).rounded(.down)
            guard position <= Self.maximumCellIndex else { continue }
            let index = Int(position)
            let sum = sums[index] ?? (0, 0, 0)
            sums[index] = (sum.time + sample.t, sum.value + sample.value, sum.count + 1)
        }
        return sums.keys.sorted().compactMap { index in
            guard let own = sums[index] else { return nil }
            var value = own.value
            var count = own.count
            if halfWindow > 0 {
                for offset in 1...halfWindow {
                    for neighbour in [index - offset, index + offset] {
                        guard let sum = sums[neighbour] else { continue }
                        value += sum.value
                        count += sum.count
                    }
                }
            }
            return Cell(index: index, time: own.time / own.count, value: value / count)
        }
    }

    /// The series' value for `cell`: its own cell's mean, else a line between its neighbours if they are close enough.
    /// `cursor` only moves forward, so a whole alignment is one pass over each series.
    private func value(in cells: [Cell], for cell: Cell, cursor: inout Int) -> Double? {
        while cursor < cells.count, cells[cursor].index < cell.index { cursor += 1 }
        if cursor < cells.count, cells[cursor].index == cell.index { return cells[cursor].value }
        guard cursor > 0, cursor < cells.count else { return nil }
        let before = cells[cursor - 1]
        let after = cells[cursor]
        let gap = after.time - before.time
        guard gap > 0, gap <= maximumGapSeconds else { return nil }
        let fraction = min(1, max(0, (cell.time - before.time) / gap))
        return before.value + fraction * (after.value - before.value)
    }
}
