import Core
import Foundation

extension WorkoutFixtureFile {
    /// A time series in one of two forms: on a regular grid (`start`, `interval`, `values` with `null` for a
    /// missing slot) or, when the samples do not sit on a grid, with explicit `times`.
    public struct Series: Codable, Sendable, Equatable {
        /// Time of the first slot, seconds from workout start. Grid form only.
        public var start: TimeInterval?
        /// Seconds between slots. Grid form only.
        public var interval: TimeInterval?
        /// One time per value. Explicit form only.
        public var times: [TimeInterval]?
        /// The values; `null` marks a grid slot with no sample.
        public var values: [Double?]

        /// Stores `samples` (ascending in time) with values rounded to `decimals` places, on a grid when they fit one.
        public init(samples: [TimedSample], decimals: Int) {
            let rounded = samples.map { Self.rounded($0.value, decimals: decimals) }
            if let grid = Self.grid(for: samples.map(\.t)) {
                var slots = [Double?](repeating: nil, count: grid.slotCount)
                for (index, slot) in grid.slots.enumerated() { slots[slot] = rounded[index] }
                start = samples.first?.t
                interval = grid.interval
                times = nil
                values = slots
            } else {
                start = nil
                interval = nil
                times = samples.map(\.t)
                values = rounded
            }
        }

        /// The samples, ascending in time.
        public var samples: [TimedSample] {
            if let times {
                return zip(times, values).compactMap { time, value in value.map { TimedSample(t: time, value: $0) } }
            }
            guard let start, let interval else { return [] }
            var result: [TimedSample] = []
            result.reserveCapacity(values.count)
            for (index, value) in values.enumerated() {
                if let value { result.append(TimedSample(t: start + Double(index) * interval, value: value)) }
            }
            return result
        }

        /// `value` rounded half away from zero to `decimals` places.
        public static func rounded(_ value: Double, decimals: Int) -> Double {
            var scale = 1.0
            for _ in 0..<max(0, decimals) { scale *= 10 }
            return (value * scale).rounded(.toNearestOrAwayFromZero) / scale
        }

        /// The regular grid the times sit on: the interval and each time's slot. `nil` when there are fewer than
        /// two times, they are not strictly ascending, they are off-grid, or the grid would be mostly empty.
        static func grid(for times: [TimeInterval]) -> (interval: TimeInterval, slots: [Int], slotCount: Int)? {
            guard let first = times.first, times.count >= 2 else { return nil }
            var interval = Double.infinity
            for index in 1..<times.count {
                let gap = times[index] - times[index - 1]
                guard gap > 0 else { return nil }
                interval = min(interval, gap)
            }
            var slots: [Int] = []
            slots.reserveCapacity(times.count)
            for time in times {
                let position = (time - first) / interval
                let slot = position.rounded()
                guard abs(position - slot) < 1e-6 else { return nil }
                slots.append(Int(slot))
            }
            let slotCount = (slots.last ?? 0) + 1
            guard slotCount <= 4 * times.count else { return nil }
            return (interval, slots, slotCount)
        }
    }

    /// Step-count samples as back-to-back slots: `counts[i]` steps in slot `i`, `null` where nothing was recorded.
    /// Slots all last `interval` seconds, or `lengths[i]` seconds when they differ.
    public struct StepSeries: Codable, Sendable, Equatable {
        /// Start of the first slot, seconds from workout start.
        public var start: TimeInterval
        /// Length shared by every slot; absent when `lengths` is used.
        public var interval: TimeInterval?
        /// Length of each slot; absent when every slot lasts `interval`.
        public var lengths: [TimeInterval]?
        /// Steps per slot; `null` for a gap.
        public var counts: [Double?]

        /// Stores ascending, non-overlapping step samples. A gap between two samples becomes one or more `null` slots.
        public init(samples: [SyntheticStepCountSample]) {
            var slotLengths: [TimeInterval] = []
            var slotCounts: [Double?] = []
            var cursor = samples.first?.start ?? 0
            for sample in samples {
                if sample.start > cursor {
                    slotLengths.append(sample.start - cursor)
                    slotCounts.append(nil)
                }
                slotLengths.append(sample.duration)
                slotCounts.append(sample.steps)
                cursor = sample.end
            }
            start = samples.first?.start ?? 0
            if let uniform = Self.uniformSlots(lengths: slotLengths, counts: slotCounts) {
                interval = uniform.interval
                lengths = nil
                counts = uniform.counts
            } else {
                interval = nil
                lengths = slotLengths
                counts = slotCounts
            }
        }

        /// The step samples, ascending.
        public var samples: [SyntheticStepCountSample] {
            var result: [SyntheticStepCountSample] = []
            var cursor = start
            for (index, count) in counts.enumerated() {
                let length = lengths.map { index < $0.count ? $0[index] : 0 } ?? interval ?? 0
                if let count, length > 0 { result.append(SyntheticStepCountSample(start: cursor, end: cursor + length, steps: count)) }
                cursor += length
            }
            return result
        }

        /// Re-expresses the slots with one shared length when every recorded slot has it and every gap is a
        /// whole number of such slots.
        private static func uniformSlots(lengths: [TimeInterval], counts: [Double?]) -> (interval: TimeInterval, counts: [Double?])? {
            guard let interval = zip(lengths, counts).first(where: { $0.1 != nil })?.0, interval > 0 else { return nil }
            var uniform: [Double?] = []
            for (length, count) in zip(lengths, counts) {
                if count != nil {
                    guard abs(length - interval) < 1e-9 else { return nil }
                    uniform.append(count)
                } else {
                    let slots = (length / interval).rounded()
                    guard slots >= 1, abs(length - slots * interval) < 1e-6 else { return nil }
                    uniform.append(contentsOf: [Double?](repeating: nil, count: Int(slots)))
                }
            }
            return (interval, uniform)
        }
    }
}
