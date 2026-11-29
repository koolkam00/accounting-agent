import XCTest
@testable import Core

/// Reference values for binary segmentation: a brute-force NumPy implementation that recomputes every segment's
/// sum of squared deviations directly (no prefix sums) —
///
///     def sse(a): return float(np.sum((a - a.mean())**2))
///     def binseg(x, lo, hi, minseg, pen, out):
///         if hi - lo < 2*minseg: return
///         best = max((sse(x[lo:hi]) - sse(x[lo:k]) - sse(x[k:hi]), -k) for k in range(lo+minseg, hi-minseg+1))
///         if best[0] > pen: k = -best[1]; out.append(k); binseg(x, lo, k, ...); binseg(x, k, hi, ...)
///
/// on 120 samples drawn as N(0,1)×40, N(3,1)×30, N(−1,1)×50 (true change points 40 and 70).
final class ChangePointTests: XCTestCase {
    private let series: [Double] = [
        -0.166, -1.081, -0.178, 0.493, 0.284, -1.539, -0.931, 0.324, -0.458, -0.036, 0.694, -1.367, 0.045, -0.316, -0.625, 0.282, -1.763,
        0.831, -0.49, 0.078, -0.148, -0.625, 0.644, -1.402, -0.532, -0.192, 0.189, 1.182, 0.492, 1.309, 0.344, -1.674, -0.659, 0.766,
        0.982, 0.069, -0.444, -0.147, -0.345, -0.371, 3.808, 1.746, 2.759, 3.47, 2.263, 3.759, 2.14, 1.508, 1.801, 4.487, 5.442, 3.743,
        2.41, 2.32, 3.185, 3.632, 3.72, 2.364, 3.235, 2.986, 3.193, 1.5, 3.16, 3.545, 2.869, 2.764, 2.415, 3.112, 0.561, 3.178, -1.046,
        0.517, -0.578, -0.447, 1.575, -1.701, 0.028, -2.248, -2.674, -1.755, -0.039, -3.272, 0.294, -2.446, -1.094, -0.295, 1.355,
        -1.295, -2.255, -0.386, -1.289, 0.346, -0.704, 0.194, -1.201, -3.557, -2.089, -1.757, -0.024, -0.522, -0.583, -1.538, -0.593,
        -0.037, -1.425, -0.789, -3.339, -0.884, -2.005, -1.159, -1.103, -0.93, -2.03, -0.86, -1.196, -1.326, 0.566, -1.733, -2.399, -1.633,
    ]

    // MARK: - binarySegmentationMeanShift

    func testMatchesBruteForceReferenceAcrossPenalties() {
        XCTAssertEqual(ChangePoint.binarySegmentationMeanShift(series, minSegment: 5, penalty: 5), [40, 70, 75])
        XCTAssertEqual(ChangePoint.binarySegmentationMeanShift(series, minSegment: 5, penalty: 30), [40, 70, 75])
        XCTAssertEqual(ChangePoint.binarySegmentationMeanShift(series, minSegment: 5, penalty: 60), [40, 75])
        XCTAssertEqual(ChangePoint.binarySegmentationMeanShift(series, minSegment: 5, penalty: 100), [40, 75])
        XCTAssertEqual(ChangePoint.binarySegmentationMeanShift(series, minSegment: 5, penalty: 200), [])
        XCTAssertEqual(ChangePoint.binarySegmentationMeanShift(series, minSegment: 5, penalty: 500), [])
    }

    func testMatchesBruteForceReferenceAcrossMinimumSegments() {
        for minimum in [1, 10, 25] {
            XCTAssertEqual(ChangePoint.binarySegmentationMeanShift(series, minSegment: minimum, penalty: 60), [40, 75], "minSegment \(minimum)")
        }
        XCTAssertEqual(ChangePoint.binarySegmentationMeanShift(series, minSegment: 0, penalty: 60), [40, 75], "values below 1 count as 1")
    }

    func testSuggestedPenaltyMatchesReferenceAndFindsTheShifts() throws {
        // d = np.diff(x); sigma = 1.482602218505602*median(|d - median(d)|)/sqrt(2); 2*sigma**2*log(len(x)) = 8.772005277515877
        // The suggested penalty uses the stricter factor 3 instead of 2.
        let penalty = try XCTUnwrap(ChangePoint.suggestedMeanShiftPenalty(for: series))
        XCTAssertEqual(penalty, 1.5 * 8.772005277515877, accuracy: 1e-9)
        XCTAssertEqual(ChangePoint.binarySegmentationMeanShift(series, minSegment: 5, penalty: penalty), [40, 70, 75])
        XCTAssertNil(ChangePoint.suggestedMeanShiftPenalty(for: [1, 2]))
        XCTAssertNil(ChangePoint.suggestedMeanShiftPenalty(for: [1, .nan, 3, 4]))
    }

    func testNoiseFreeStepIsLocatedExactly() {
        let step = [Double](repeating: 2, count: 12) + [Double](repeating: 5, count: 9)
        XCTAssertEqual(ChangePoint.binarySegmentationMeanShift(step, minSegment: 2, penalty: 1), [12])
        let twoSteps = [Double](repeating: 0, count: 10) + [Double](repeating: 4, count: 10) + [Double](repeating: 1, count: 10)
        XCTAssertEqual(ChangePoint.binarySegmentationMeanShift(twoSteps, minSegment: 3, penalty: 1), [10, 20])
        // Result [k] means x[..<k] and x[k...] differ: k is the first sample of the new level.
        XCTAssertEqual(step[11], 2)
        XCTAssertEqual(step[12], 5)
    }

    /// Change-point recovery under noise: two planted 4σ shifts are found within ±3 samples for every seed.
    func testPlantedShiftsAreRecoveredWithinAFewSamplesUnderNoise() throws {
        for seed in 1...10 as ClosedRange<UInt64> {
            var generator = SeededGenerator(seed: seed)
            let values: [Double] = (0..<300).map { index in
                let level = index < 100 ? 0.0 : (index < 200 ? 4.0 : 0.0)
                return level + generator.nextGaussian()
            }
            let penalty = try XCTUnwrap(ChangePoint.suggestedMeanShiftPenalty(for: values))
            XCTAssertEqual(penalty, 3 * log(300.0), accuracy: 5, "σ̂ ≈ 1 despite the shifts, seed \(seed)")
            let found = ChangePoint.binarySegmentationMeanShift(values, minSegment: 10, penalty: penalty)
            XCTAssertEqual(found.count, 2, "seed \(seed): \(found)")
            guard found.count == 2 else { continue }
            XCTAssertLessThanOrEqual(abs(found[0] - 100), 3, "seed \(seed)")
            XCTAssertLessThanOrEqual(abs(found[1] - 200), 3, "seed \(seed)")
        }
    }

    /// Pure noise should almost never produce a change point with the suggested penalty: the Monte Carlo rate is
    /// ≈ 0.3–0.5 % per series (n = 200, minSegment 10), so 200 seeded series may contain at most a handful.
    func testPureNoiseRarelyYieldsAChangePointWithTheSuggestedPenalty() throws {
        var falsePositives = 0
        var bicFalsePositives = 0
        for seed in 100...299 as ClosedRange<UInt64> {
            var generator = SeededGenerator(seed: seed)
            let values = (0..<200).map { _ in generator.nextGaussian(mean: 250, standardDeviation: 6) }
            let penalty = try XCTUnwrap(ChangePoint.suggestedMeanShiftPenalty(for: values))
            if !ChangePoint.binarySegmentationMeanShift(values, minSegment: 10, penalty: penalty).isEmpty { falsePositives += 1 }
            if !ChangePoint.binarySegmentationMeanShift(values, minSegment: 10, penalty: penalty * 2 / 3).isEmpty { bicFalsePositives += 1 }
        }
        XCTAssertLessThanOrEqual(falsePositives, 4, "at most 2 % of pure-noise series may trigger")
        XCTAssertGreaterThanOrEqual(bicFalsePositives, falsePositives, "the BIC penalty is never stricter")
    }

    func testMinimumSegmentIsRespected() {
        // A two-sample blip cannot be isolated when segments must hold at least 5 samples.
        var blip = [Double](repeating: 0, count: 40)
        blip[20] = 50
        blip[21] = 50
        let isolated = ChangePoint.binarySegmentationMeanShift(blip, minSegment: 1, penalty: 10)
        XCTAssertEqual(isolated, [20, 22])
        for changePoint in ChangePoint.binarySegmentationMeanShift(blip, minSegment: 5, penalty: 10) {
            XCTAssertGreaterThanOrEqual(changePoint, 5)
            XCTAssertLessThanOrEqual(changePoint, 35)
        }
        let spaced = ChangePoint.binarySegmentationMeanShift(series, minSegment: 12, penalty: 5)
        for (earlier, later) in zip([0] + spaced, spaced + [series.count]) {
            XCTAssertGreaterThanOrEqual(later - earlier, 12)
        }
    }

    func testDegenerateInputsGiveNoChangePoints() {
        XCTAssertEqual(ChangePoint.binarySegmentationMeanShift([], minSegment: 1, penalty: 0), [])
        XCTAssertEqual(ChangePoint.binarySegmentationMeanShift([1], minSegment: 1, penalty: 0), [])
        XCTAssertEqual(ChangePoint.binarySegmentationMeanShift([Double](repeating: 0.1, count: 50), minSegment: 1, penalty: 0), [], "constant series")
        XCTAssertEqual(ChangePoint.binarySegmentationMeanShift([1, 2, 3, 4, 5], minSegment: 3, penalty: 0), [], "shorter than 2·minSegment")
        XCTAssertEqual(ChangePoint.binarySegmentationMeanShift([1, 2, .nan, 4, 5, 6], minSegment: 1, penalty: 0), [])
        XCTAssertEqual(ChangePoint.binarySegmentationMeanShift(series, minSegment: 5, penalty: .nan), [])
        XCTAssertEqual(ChangePoint.binarySegmentationMeanShift(series, minSegment: 5, penalty: .infinity), [])
        // A negative penalty behaves like zero (it cannot make a rounding-level gain count).
        XCTAssertEqual(ChangePoint.binarySegmentationMeanShift([Double](repeating: 3, count: 20), minSegment: 2, penalty: -5), [])
    }

    func testResultIsSortedAndStrictlyInsideTheSeries() {
        let found = ChangePoint.binarySegmentationMeanShift(series, minSegment: 2, penalty: 3)
        XCTAssertEqual(found, found.sorted())
        XCTAssertEqual(Set(found).count, found.count)
        XCTAssertTrue(found.allSatisfy { $0 >= 2 && $0 <= series.count - 2 })
    }
}
