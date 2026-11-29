import Foundation

/// Order statistics without a full sort (Hoare's quickselect, median-of-three pivot, no randomness, so results
/// and run time are reproducible). Used where a median sits inside a hot loop — every iteration of the Huber fit.
enum Selection {
    /// Median of finite values: the middle value, or the mean of the two middle values for an even count.
    /// Equal to `Stats.median` for finite input, in O(n) expected time. `nil` for an empty array.
    /// - Precondition: every value is finite (NaN would break the ordering; callers validate first).
    static func median(ofFinite values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        var scratch = values
        let upperMiddle = scratch.count / 2
        return scratch.withUnsafeMutableBufferPointer { buffer -> Double in
            select(buffer, index: upperMiddle)
            let upper = buffer[upperMiddle]
            guard buffer.count % 2 == 0 else { return upper }
            // After selection everything left of `upperMiddle` is ≤ it; the lower middle is the largest of those.
            var lower = buffer[0]
            for index in 1..<upperMiddle where buffer[index] > lower { lower = buffer[index] }
            return (lower + upper) / 2
        }
    }

    /// Rearranges `buffer` so that `buffer[index]` holds the value a full sort would put there, with nothing
    /// larger before it and nothing smaller after it.
    static func select(_ buffer: UnsafeMutableBufferPointer<Double>, index: Int) {
        guard index >= 0, index < buffer.count else { return }
        var low = 0
        var high = buffer.count - 1
        while low < high {
            let pivot = medianOfThree(buffer[low], buffer[low + (high - low) / 2], buffer[high])
            var left = low
            var right = high
            while left <= right {
                while buffer[left] < pivot { left += 1 }
                while buffer[right] > pivot { right -= 1 }
                if left <= right {
                    let saved = buffer[left]
                    buffer[left] = buffer[right]
                    buffer[right] = saved
                    left += 1
                    right -= 1
                }
            }
            // buffer[low...right] ≤ pivot ≤ buffer[left...high], and right < left.
            if index <= right {
                high = right
            } else if index >= left {
                low = left
            } else {
                return      // index lies strictly between: it already holds the pivot value
            }
        }
    }

    private static func medianOfThree(_ a: Double, _ b: Double, _ c: Double) -> Double {
        max(min(a, b), min(max(a, b), c))
    }
}
