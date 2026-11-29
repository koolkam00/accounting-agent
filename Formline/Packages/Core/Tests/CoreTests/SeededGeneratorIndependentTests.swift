import XCTest
@testable import Core

/// Review tests: `SeededGenerator` against a second transcription of the two published algorithms, written here
/// from the authors' C sources (Vigna, `splitmix64.c` and `xoshiro256starstar.c`) and anchored by known-answer
/// vectors before it is trusted as a reference.
final class SeededGeneratorIndependentTests: XCTestCase {
    /// `splitmix64.c`: `z = (x += 0x9e3779b97f4a7c15); z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9; …`
    private struct ReferenceSplitMix {
        var x: UInt64

        mutating func next() -> UInt64 {
            x = x &+ 0x9e37_79b9_7f4a_7c15
            var z = x
            z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
            z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
            return z ^ (z >> 31)
        }
    }

    /// `xoshiro256starstar.c`, state as the array `s[4]` of the original.
    private struct ReferenceXoshiro {
        var s: [UInt64]

        init(state: [UInt64]) { s = state }

        init(seed: UInt64) {
            var mixer = ReferenceSplitMix(x: seed)
            s = (0..<4).map { _ in mixer.next() }
        }

        private func rotl(_ x: UInt64, _ k: Int) -> UInt64 { (x << UInt64(k)) | (x >> UInt64(64 - k)) }

        mutating func next() -> UInt64 {
            let result = rotl(s[1] &* 5, 7) &* 9
            let t = s[1] << 17
            s[2] ^= s[0]
            s[3] ^= s[1]
            s[1] ^= s[2]
            s[0] ^= s[3]
            s[2] ^= t
            s[3] = rotl(s[3], 45)
            return result
        }

        /// The next output without advancing this copy.
        func peek() -> UInt64 {
            var copy = self
            return copy.next()
        }
    }

    /// The reference must itself be right before anything is compared with it.
    /// SplitMix64 from seed 1234567 is the widely published vector. For xoshiro256** from state {1, 2, 3, 4} the
    /// first outputs can be followed by hand: `rotl(2·5, 7)·9 = 10·128·9 = 11520`; the update leaves `s[1] = 0`,
    /// so the second output is 0; then `s[1] = 262149` and `rotl(262149·5, 7)·9 = 1310745·1152 = 1509978240`.
    func testReferenceTranscriptionsReproduceKnownAnswerVectors() {
        var mixer = ReferenceSplitMix(x: 1_234_567)
        XCTAssertEqual((0..<5).map { _ in mixer.next() },
                       [6_457_827_717_110_365_317, 3_203_168_211_198_807_973, 9_817_491_932_198_370_423,
                        4_593_380_528_125_082_431, 16_408_922_859_458_223_821])
        var xoshiro = ReferenceXoshiro(state: [1, 2, 3, 4])
        XCTAssertEqual((0..<3).map { _ in xoshiro.next() }, [11_520, 0, 1_509_978_240])
    }

    func testIntegerStreamEqualsTheReferenceForManySeeds() {
        var seeds: [UInt64] = [0, 1, 2, 42, 1_234_567, 0x0123_4567_89AB_CDEF, UInt64.max, UInt64.max - 1, 1 << 63]
        var picker = ReferenceSplitMix(x: 99)
        for _ in 0..<40 { seeds.append(picker.next()) }
        for seed in seeds {
            var generator = SeededGenerator(seed: seed)
            var reference = ReferenceXoshiro(seed: seed)
            for draw in 0..<200 {
                XCTAssertEqual(generator.next(), reference.next(), "seed \(seed), draw \(draw)")
            }
        }
    }

    func testUniformIsTheTop53BitsOfOneOutput() {
        var generator = SeededGenerator(seed: 31_337)
        var reference = ReferenceXoshiro(seed: 31_337)
        for _ in 0..<500 {
            let bits = reference.next() >> 11
            let uniform = generator.nextUniform()
            XCTAssertEqual(uniform, Double(bits) / 9_007_199_254_740_992.0)       // 2⁵³, exact
            XCTAssertEqual(UInt64(uniform * 9_007_199_254_740_992.0), bits, "all 53 bits survive")
            XCTAssertTrue(uniform >= 0 && uniform < 1)
        }
    }

    /// The Gaussian is Marsaglia's polar method on pairs of uniforms. Recomputed here from the reference stream
    /// with the C library's logarithm: the values must agree to rounding (the implementation's own logarithm is
    /// a series, chosen to be bit-reproducible), and each call must consume exactly the pairs the method rejects
    /// plus one — never an odd number of outputs.
    func testGaussianIsThePolarMethodOnTheSameStream() {
        for seed in [0, 7, 2024, UInt64.max] as [UInt64] {
            var generator = SeededGenerator(seed: seed)
            var reference = ReferenceXoshiro(seed: seed)
            var rejections = 0
            for draw in 0..<2000 {
                var expected = Double.nan
                while true {
                    let u = 2 * (Double(reference.next() >> 11) * 0x1.0p-53) - 1
                    let v = 2 * (Double(reference.next() >> 11) * 0x1.0p-53) - 1
                    let s = u * u + v * v
                    if s >= 1 || s == 0 {
                        rejections += 1
                        continue
                    }
                    expected = u * (-2 * log(s) / s).squareRoot()
                    break
                }
                let actual = generator.nextGaussian()
                XCTAssertEqual(actual, expected, accuracy: 1e-13 * max(1, abs(expected)), "seed \(seed), draw \(draw)")
                var probe = generator
                XCTAssertEqual(probe.next(), reference.peek(), "streams stay aligned after draw \(draw)")
            }
            // Acceptance probability is π/4, so about 21.5 % of pairs are rejected (2000 draws: 547 ± 26).
            XCTAssertEqual(Double(rejections), 547, accuracy: 110, "seed \(seed)")
        }
    }

    /// Same seed, same everything — across fresh instances, copies, and every Core routine that takes a generator.
    func testEveryConsumerIsReproducibleFromTheSeed() throws {
        func run(seed: UInt64) throws -> [Double] {
            var generator = SeededGenerator(seed: seed)
            var trace = [Double]()
            trace.append(generator.nextUniform())
            trace.append(generator.nextGaussian(mean: 3, standardDeviation: 0.5))
            trace.append(Double(RandomSampling.uniformIndex(below: 1_000_003, using: &generator)))
            trace += RandomSampling.resampleIndices(count: 12, using: &generator).map(Double.init)
            trace += Stats.blockBootstrapIndices(count: 40, blockLength: 7, using: &generator).map(Double.init)
            let sample = (0..<25).map { _ in generator.nextGaussian(mean: 170, standardDeviation: 5) }
            let interval = try XCTUnwrap(Stats.bootstrapCI(sample, statistic: Stats.median, resamples: 300, level: 0.95, using: &generator))
            trace += [interval.lower, interval.upper]
            trace.append(Double(generator.next() >> 12))
            return trace
        }
        let first = try run(seed: 20_261_129)
        XCTAssertEqual(first, try run(seed: 20_261_129), "bit-identical on a second run")
        XCTAssertNotEqual(first, try run(seed: 20_261_130))
        XCTAssertEqual(first.count, 1 + 1 + 1 + 12 + 40 + 2 + 1)
    }

    /// Lemire's bounded integers: in range and unbiased for awkward bounds (χ² against the uniform distribution).
    func testUniformIndexPassesAChiSquareTestForSeveralBounds() {
        var generator = SeededGenerator(seed: 606)
        for (bound, critical) in [(3, 13.82), (7, 22.46), (10, 27.88), (37, 67.99)] {      // 99.9th percentile, df = bound − 1
            var counts = [Int](repeating: 0, count: bound)
            let draws = 2000 * bound
            for _ in 0..<draws { counts[RandomSampling.uniformIndex(below: bound, using: &generator)] += 1 }
            let expected = Double(draws) / Double(bound)
            let chiSquare = counts.reduce(0.0) { $0 + (Double($1) - expected) * (Double($1) - expected) / expected }
            XCTAssertLessThan(chiSquare, critical, "bound \(bound)")
        }
        // Bounds near the top of the range exercise the rejection branch and must stay in range.
        for bound in [Int.max, Int.max - 1, (Int.max / 3) * 2 + 1, 1 << 62] {
            for _ in 0..<200 {
                let index = RandomSampling.uniformIndex(below: bound, using: &generator)
                XCTAssertTrue(index >= 0 && index < bound)
            }
        }
        // With a bound of 2⁶³ − 1 the result is essentially the top 63 bits: both halves must be reachable.
        var upperHalf = 0
        for _ in 0..<64 {
            if RandomSampling.uniformIndex(below: Int.max, using: &generator) > Int.max / 2 { upperHalf += 1 }
        }
        XCTAssertTrue((12...52).contains(upperHalf), "about half of 64 draws land in the upper half: \(upperHalf)")
    }
}
