import Foundation

/// Sampling primitives that depend only on the generator's 64-bit stream, never on the standard library's own
/// `random(in:using:)` algorithms (which are allowed to change between Swift releases). With a
/// `SeededGenerator` this makes every resampling routine in Core reproducible across platforms and toolchains.
public enum RandomSampling {
    /// Uniform integer in `0 ..< count` (Lemire's multiply-shift method with rejection, so there is no modulo bias).
    /// Returns 0 when `count ≤ 1`.
    public static func uniformIndex(below count: Int, using generator: inout some RandomNumberGenerator) -> Int {
        guard count > 1 else { return 0 }
        let bound = UInt64(count)
        var product = generator.next().multipliedFullWidth(by: bound)
        if product.low < bound {
            let threshold = (0 &- bound) % bound
            while product.low < threshold {
                product = generator.next().multipliedFullWidth(by: bound)
            }
        }
        return Int(product.high)
    }

    /// Uniform `Double` in `[0, 1)` from the top 53 bits of one 64-bit output.
    public static func uniform(using generator: inout some RandomNumberGenerator) -> Double {
        Double(generator.next() >> 11) * 0x1.0p-53
    }

    /// `count` indices drawn with replacement from `0 ..< count` (the ordinary i.i.d. bootstrap resample).
    public static func resampleIndices(count: Int, using generator: inout some RandomNumberGenerator) -> [Int] {
        guard count > 0 else { return [] }
        var indices = [Int]()
        indices.reserveCapacity(count)
        for _ in 0..<count {
            indices.append(uniformIndex(below: count, using: &generator))
        }
        return indices
    }
}
