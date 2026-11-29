import XCTest
@testable import Core

/// Reference values come from an independent pure-Python implementation of SplitMix64 + xoshiro256** (and of the
/// polar-method Gaussian with the same series logarithm). The Python SplitMix64 was first checked against the
/// published vector for seed 1234567 (6457827717110365317, 3203168211198807973, …), and the first xoshiro256**
/// output for seed 0, 0x99EC5F36CB75F2B4, is the value other implementations document.
///
///     def splitmix(state):
///         state = (state + 0x9E3779B97F4A7C15) & M; z = state
///         z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & M
///         z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & M
///         return state, z ^ (z >> 31)
///     def next(s):   # xoshiro256**
///         result = (rotl((s[1] * 5) & M, 7) * 9) & M; t = (s[1] << 17) & M
///         s[2] ^= s[0]; s[3] ^= s[1]; s[1] ^= s[2]; s[0] ^= s[3]; s[2] ^= t; s[3] = rotl(s[3], 45)
///         return result
///     uniform  = (next() >> 11) * 2.0**-53
///     gaussian = polar method: u, v = 2*uniform()-1 (twice); s = u*u+v*v; reject s >= 1 or s == 0;
///                u * sqrt(-2*dlog(s)/s), dlog = the 13-term atanh series in SeededGenerator.deterministicLog
final class SeededGeneratorTests: XCTestCase {
    func testIntegerStreamMatchesXoshiro256StarStarReference() {
        let expected: [(seed: UInt64, values: [UInt64])] = [
            (0, [11_091_344_671_253_066_420, 13_793_997_310_169_335_082, 1_900_383_378_846_508_768,
                 7_684_712_102_626_143_532, 13_521_403_990_117_723_737]),
            (42, [1_546_998_764_402_558_742, 6_990_951_692_964_543_102, 12_544_586_762_248_559_009,
                  17_057_574_109_182_124_193, 18_295_552_978_065_317_476]),
            (0xDEAD_BEEF, [14_219_364_052_333_592_195, 7_332_719_151_195_188_792, 6_122_488_799_882_574_371,
                           4_799_409_443_904_522_999, 18_090_429_560_773_761_838]),
        ]
        for entry in expected {
            var generator = SeededGenerator(seed: entry.seed)
            XCTAssertEqual(entry.values.map { _ in generator.next() }, entry.values, "seed \(entry.seed)")
        }
        XCTAssertEqual(expected[0].values[0], 0x99EC_5F36_CB75_F2B4)
    }

    func testUniformsAreBitIdenticalToReference() {
        var zero = SeededGenerator(seed: 0)
        XCTAssertEqual((0..<4).map { _ in zero.nextUniform() },
                       [0.6012629994179048, 0.7477740925472398, 0.10301998939503632, 0.4165890778296456])
        var fortyTwo = SeededGenerator(seed: 42)
        XCTAssertEqual((0..<4).map { _ in fortyTwo.nextUniform() },
                       [0.08386297105988216, 0.3789802506626686, 0.6800434110281394, 0.9246929453253876])
    }

    /// Exact equality on purpose: identical seeds must give identical Gaussian sequences on every platform.
    func testGaussiansAreBitIdenticalToReference() {
        var zero = SeededGenerator(seed: 0)
        XCTAssertEqual((0..<6).map { _ in zero.nextGaussian() },
                       [0.5981026483626094, -0.8950525532379916, -2.415606685712082,
                        -0.762640652183899, -0.036682456977549294, 0.5958031557060004])
        var fortyTwo = SeededGenerator(seed: 42)
        XCTAssertEqual((0..<6).map { _ in fortyTwo.nextGaussian() },
                       [-0.7262191382447857, 0.22162270150359337, 0.46417731016247366,
                        1.476249461018415, 1.0078198992420604, 1.0272109607595326])
        var beef = SeededGenerator(seed: 0xDEAD_BEEF)
        XCTAssertEqual((0..<6).map { _ in beef.nextGaussian() },
                       [1.382406996424062, -0.8395558222438894, 0.20944905031614666,
                        0.33818089665370715, 0.680363222292561, -2.1179712281932206])
        var seven = SeededGenerator(seed: 7)
        XCTAssertEqual((0..<3).map { _ in seven.nextGaussian(mean: 10, standardDeviation: 2) },
                       [11.928723705451036, 9.392139752268687, 10.609588716652773])
    }

    func testSameSeedRepeatsAndDifferentSeedsDiffer() {
        var a = SeededGenerator(seed: 2026)
        var b = SeededGenerator(seed: 2026)
        var c = SeededGenerator(seed: 2027)
        let fromA = (0..<50).map { _ in a.next() }
        XCTAssertEqual(fromA, (0..<50).map { _ in b.next() })
        XCTAssertNotEqual(fromA, (0..<50).map { _ in c.next() })
        XCTAssertEqual(a, b, "equal state after equal draws")
    }

    func testCopyForksTheStream() {
        var original = SeededGenerator(seed: 5)
        _ = original.next()
        var fork = original
        XCTAssertEqual(original.nextGaussian(), fork.nextGaussian())
    }

    func testUniformStaysInUnitIntervalWithUniformMoments() {
        var generator = SeededGenerator(seed: 11)
        let count = 100_000
        let values = (0..<count).map { _ in generator.nextUniform() }
        XCTAssertTrue(values.allSatisfy { $0 >= 0 && $0 < 1 })
        // Standard error of the mean is 0.289/√n ≈ 0.0009; tolerance is > 5 standard errors.
        XCTAssertEqual(Stats.mean(values) ?? .nan, 0.5, accuracy: 0.005)
        XCTAssertEqual(Stats.variance(values) ?? .nan, 1.0 / 12.0, accuracy: 0.002)
        XCTAssertEqual(Double(values.filter { $0 < 0.25 }.count) / Double(count), 0.25, accuracy: 0.006)
    }

    func testGaussianHasNormalMomentsAndTails() {
        var generator = SeededGenerator(seed: 2024)
        let count = 200_000
        let values = (0..<count).map { _ in generator.nextGaussian() }
        let mean = Stats.mean(values) ?? .nan
        let deviation = Stats.standardDeviation(values) ?? .nan
        XCTAssertEqual(mean, 0, accuracy: 0.012)             // SE ≈ 0.0022
        XCTAssertEqual(deviation, 1, accuracy: 0.01)         // SE ≈ 0.0016
        let skew = values.reduce(0) { $0 + pow(($1 - mean) / deviation, 3) } / Double(count)
        let kurtosis = values.reduce(0) { $0 + pow(($1 - mean) / deviation, 4) } / Double(count)
        XCTAssertEqual(skew, 0, accuracy: 0.03)              // SE ≈ 0.0055
        XCTAssertEqual(kurtosis, 3, accuracy: 0.06)          // SE ≈ 0.011
        XCTAssertEqual(Double(values.filter { abs($0) < 1.959964 }.count) / Double(count), 0.95, accuracy: 0.003)
        XCTAssertEqual(Double(values.filter { abs($0) > 3 }.count) / Double(count), 0.0027, accuracy: 0.0006)
    }

    func testGaussianHonoursMeanAndStandardDeviation() {
        var generator = SeededGenerator(seed: 3)
        let values = (0..<50_000).map { _ in generator.nextGaussian(mean: -4, standardDeviation: 0.25) }
        XCTAssertEqual(Stats.mean(values) ?? .nan, -4, accuracy: 0.006)
        XCTAssertEqual(Stats.standardDeviation(values) ?? .nan, 0.25, accuracy: 0.004)
    }

    /// The platform-independent logarithm agrees with libm to a few ulp everywhere it is used and beyond.
    func testDeterministicLogMatchesLibmToAFewUlp() {
        var generator = SeededGenerator(seed: 1)
        var worst = 0.0
        for _ in 0..<20_000 {
            let x = max(generator.nextUniform(), 1e-300)
            let expected = log(x)
            guard expected != 0 else { continue }
            worst = max(worst, abs(SeededGenerator.deterministicLog(x) - expected) / abs(expected))
        }
        XCTAssertLessThan(worst, 2e-15)
        for x in [Double.leastNonzeroMagnitude, Double.leastNormalMagnitude / 1024, Double.leastNormalMagnitude, 1e-100, 0.5, 0.9999999999999999, 1.0, 1.4142135623730951, 2.0, 12345.678, 1e300] {
            let expected = log(x)
            XCTAssertEqual(SeededGenerator.deterministicLog(x), expected, accuracy: 4e-16 * max(1, abs(expected)), "x = \(x)")
        }
    }

    func testDrivesStandardLibraryRandomAPIsReproducibly() {
        var a = SeededGenerator(seed: 77)
        var b = SeededGenerator(seed: 77)
        XCTAssertEqual((0..<20).map { _ in Int.random(in: 0..<1000, using: &a) }, (0..<20).map { _ in Int.random(in: 0..<1000, using: &b) })
        XCTAssertEqual(Array(0..<30).shuffled(using: &a), Array(0..<30).shuffled(using: &b))
        XCTAssertEqual(Double.random(in: 0..<1, using: &a), Double.random(in: 0..<1, using: &b))
    }

    // MARK: - RandomSampling

    /// Reference: Lemire's method in Python over the same stream —
    ///     x = next(); m = x * n; low = m & M
    ///     if low < n: thr = (2**64 - n) % n;  while low < thr: redraw
    ///     return m >> 64
    func testUniformIndexMatchesReference() {
        var ten = SeededGenerator(seed: 99)
        XCTAssertEqual((0..<12).map { _ in RandomSampling.uniformIndex(below: 10, using: &ten) }, [3, 5, 3, 8, 7, 2, 2, 0, 8, 5, 7, 1])
        var seven = SeededGenerator(seed: 99)
        XCTAssertEqual((0..<12).map { _ in RandomSampling.uniformIndex(below: 7, using: &seven) }, [2, 3, 2, 5, 5, 1, 1, 0, 5, 4, 5, 1])
    }

    func testUniformIndexIsUnbiasedAndInRange() {
        var generator = SeededGenerator(seed: 8)
        var counts = [Int](repeating: 0, count: 6)
        let draws = 60_000
        for _ in 0..<draws { counts[RandomSampling.uniformIndex(below: 6, using: &generator)] += 1 }
        for count in counts {
            // Expected 10 000 per bin, binomial SD ≈ 91; ±400 is > 4 SD.
            XCTAssertEqual(Double(count), 10_000, accuracy: 400)
        }
        XCTAssertEqual(RandomSampling.uniformIndex(below: 1, using: &generator), 0)
        XCTAssertEqual(RandomSampling.uniformIndex(below: 0, using: &generator), 0)
        XCTAssertEqual(RandomSampling.uniformIndex(below: -3, using: &generator), 0)
    }

    func testUniformAndResampleIndices() {
        var a = SeededGenerator(seed: 4)
        var b = SeededGenerator(seed: 4)
        XCTAssertEqual(RandomSampling.uniform(using: &a), b.nextUniform())
        let indices = RandomSampling.resampleIndices(count: 25, using: &a)
        XCTAssertEqual(indices.count, 25)
        XCTAssertTrue(indices.allSatisfy { (0..<25).contains($0) })
        XCTAssertLessThan(Set(indices).count, 25, "sampling with replacement repeats some indices")
        XCTAssertEqual(RandomSampling.resampleIndices(count: 0, using: &a), [])
    }
}
