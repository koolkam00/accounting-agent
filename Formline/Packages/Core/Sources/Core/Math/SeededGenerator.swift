import Foundation

/// Deterministic pseudo-random generator for tests, fixtures and bootstrap resampling.
///
/// **Algorithm.** xoshiro256\*\* (Blackman & Vigna 2018) whose 256-bit state is filled from the seed with
/// SplitMix64, the seeding procedure the xoshiro authors recommend. Every operation is integer arithmetic or
/// correctly-rounded IEEE-754 arithmetic (`+ − × ÷ √`), so a given seed produces bit-identical sequences of
/// integers, uniforms AND Gaussians on every platform and toolchain. No libm `log`/`cos` is used, because
/// those are not correctly rounded and can differ in the last bit between Linux and Apple platforms.
///
/// Not cryptographically secure. Never use it for anything but simulation and resampling.
public struct SeededGenerator: RandomNumberGenerator, Sendable, Equatable {
    private var s0: UInt64
    private var s1: UInt64
    private var s2: UInt64
    private var s3: UInt64

    /// Any seed is valid, including 0 (SplitMix64 never yields the all-zero state xoshiro cannot leave).
    public init(seed: UInt64) {
        var state = seed
        s0 = Self.splitMix64(&state)
        s1 = Self.splitMix64(&state)
        s2 = Self.splitMix64(&state)
        s3 = Self.splitMix64(&state)
    }

    /// Next 64 uniformly distributed bits.
    public mutating func next() -> UInt64 {
        let result = Self.rotateLeft(s1 &* 5, 7) &* 9
        let t = s1 << 17
        s2 ^= s0
        s3 ^= s1
        s1 ^= s2
        s0 ^= s3
        s2 ^= t
        s3 = Self.rotateLeft(s3, 45)
        return result
    }

    /// Uniform in `[0, 1)` with 53 random bits: the top 53 bits of `next()` times 2⁻⁵³.
    public mutating func nextUniform() -> Double {
        Double(next() >> 11) * 0x1.0p-53
    }

    /// Normally distributed value.
    ///
    /// Marsaglia's polar method with a deterministic natural logarithm (see `deterministicLog`). Each call
    /// consumes an even number of 64-bit outputs (two per attempt, ≈ 1.27 attempts on average); the second
    /// deviate of each pair is discarded so that calls stay independent of earlier `mean`/`standardDeviation`
    /// arguments and of interleaved `nextUniform()` calls.
    public mutating func nextGaussian(mean: Double = 0, standardDeviation: Double = 1) -> Double {
        while true {
            let u = 2 * nextUniform() - 1
            let v = 2 * nextUniform() - 1
            let s = u * u + v * v
            if s >= 1 || s == 0 { continue }
            let z = u * (-2 * Self.deterministicLog(s) / s).squareRoot()
            return mean + standardDeviation * z
        }
    }

    // MARK: - Internals

    private static func splitMix64(_ state: inout UInt64) -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    private static func rotateLeft(_ x: UInt64, _ k: UInt64) -> UInt64 {
        (x << k) | (x >> (64 - k))
    }

    /// Natural logarithm built only from exact operations (`significand`, `exponent`) and correctly-rounded
    /// IEEE arithmetic, so the result is bit-identical on every platform. Accurate to a few ulp, which is far
    /// below anything a simulation can notice.
    ///
    /// `x = m · 2^e` with `m ∈ [1/√2, √2)`; `ln m = 2·atanh(s)`, `s = (m − 1)/(m + 1)`, `|s| ≤ 0.1716`, summed as
    /// a fixed 13-term odd series (truncation error < 1e-19 relative).
    /// - Precondition: `x` is finite and > 0 (callers pass `s ∈ (0, 1)`).
    static func deterministicLog(_ x: Double) -> Double {
        var mantissa = x.significand            // [1, 2)
        var exponent = Double(x.exponent)
        if mantissa > 1.4142135623730951 {
            mantissa *= 0.5                     // exact
            exponent += 1
        }
        let s = (mantissa - 1) / (mantissa + 1)
        let s2 = s * s
        var series = 1.0 / 25.0
        for denominator in stride(from: 23.0, through: 1.0, by: -2.0) {
            series = series * s2 + 1.0 / denominator
        }
        return 2 * s * series + exponent * 0.6931471805599453
    }
}
