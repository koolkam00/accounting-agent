import XCTest
@testable import Core

/// Reference values: brute force in NumPy — for every admissible knot k, an ordinary least-squares fit of
/// `y ~ [1, max(0, x − x[k])]` with `np.linalg.lstsq`, keeping the smallest sum of squared errors:
///
///     for k in range(minseg-1, n-minseg):
///         A = np.column_stack([np.ones(n), np.maximum(0, x - x[k])])
///         beta = np.linalg.lstsq(A, y, rcond=None)[0];  sse = np.sum((y - A@beta)**2)
///
/// Data: x = 0, 0.5, …, 29.5;  y = 3 + 0.4·max(0, x − 17) + N(0, 0.3), rounded to 3 decimals.
final class HingeOnsetTests: XCTestCase {
    private let x = (0..<60).map { Double($0) * 0.5 }
    private let y = [2.676, 2.894, 2.6, 2.946, 2.926, 3.748, 3.337, 2.986, 2.768, 2.249, 2.347, 3.035, 3.39, 3.329, 2.697, 2.886, 3.068,
                     2.605, 3.2, 3.109, 3.282, 3.293, 3.276, 2.727, 2.477, 3.123, 2.675, 2.692, 3.087, 2.909, 3.147, 3.551, 2.923, 2.698,
                     3.033, 3.221, 3.938, 3.836, 3.793, 3.814, 4.588, 4.178, 4.178, 4.103, 5.274, 5.178, 5.581, 5.375, 5.475, 5.822, 6.101,
                     6.037, 7.037, 7.141, 7.786, 7.184, 7.542, 7.877, 7.851, 8.297]

    func testMatchesBruteForceReference() throws {
        let fit = try XCTUnwrap(ChangePoint.hingeOnset(x: x, y: y, minSegment: 5))
        XCTAssertEqual(fit.breakIndex, 34)
        XCTAssertEqual(fit.breakpoint, 17.0)
        XCTAssertEqual(fit.baseline, 2.9591611510791376, accuracy: 1e-10)
        XCTAssertEqual(fit.slope, 0.4144389596015495, accuracy: 1e-10)
        XCTAssertEqual(fit.hingeSSE, 6.42389830481461, accuracy: 1e-9)
        XCTAssertEqual(fit.lineSSE, 50.24630862011671, accuracy: 1e-9)
        XCTAssertEqual(fit.constantSSE, 168.07477839999999, accuracy: 1e-9)
        XCTAssertEqual(fit.sampleCount, 60)
        // "so callers can decide whether a break is real": the hinge explains 96 % of the variation and beats a
        // single line by 87 %.
        XCTAssertEqual(fit.varianceExplained, 1 - 6.42389830481461 / 168.07477839999999, accuracy: 1e-10)
        XCTAssertEqual(fit.improvementOverLine, 1 - 6.42389830481461 / 50.24630862011671, accuracy: 1e-10)
        XCTAssertEqual(fit.value(at: 10), fit.baseline)
        XCTAssertEqual(fit.value(at: 27), fit.baseline + 10 * fit.slope, accuracy: 1e-12)
    }

    func testNoiseFreeHingeIsRecoveredExactly() throws {
        let positions = (0..<80).map { Double($0) * 0.25 }
        for knot in [10, 37, 69] {
            let values = positions.map { 250 + 1.5 * max(0, $0 - positions[knot]) }
            let fit = try XCTUnwrap(ChangePoint.hingeOnset(x: positions, y: values, minSegment: 3))
            XCTAssertEqual(fit.breakIndex, knot)
            XCTAssertEqual(fit.breakpoint, positions[knot])
            XCTAssertEqual(fit.baseline, 250, accuracy: 1e-9)
            XCTAssertEqual(fit.slope, 1.5, accuracy: 1e-9)
            XCTAssertEqual(fit.hingeSSE, 0, accuracy: 1e-9)
            XCTAssertGreaterThan(fit.lineSSE, 1)
            XCTAssertEqual(fit.varianceExplained, 1, accuracy: 1e-9)
        }
    }

    func testNegativeSlopeAndUnevenSpacing() throws {
        // Uneven but ascending positions; the level falls after x = 40.
        var generator = SeededGenerator(seed: 6)
        var positions = [Double]()
        var position = 0.0
        for _ in 0..<70 {
            position += 0.5 + generator.nextUniform()
            positions.append(position)
        }
        let knot = 45
        let values = positions.map { 9 - 0.3 * max(0, $0 - positions[knot]) }
        let fit = try XCTUnwrap(ChangePoint.hingeOnset(x: positions, y: values, minSegment: 4))
        XCTAssertEqual(fit.breakIndex, knot)
        XCTAssertEqual(fit.slope, -0.3, accuracy: 1e-9)
        XCTAssertEqual(fit.baseline, 9, accuracy: 1e-9)
    }

    /// Invariant: hingeOnset finds a planted break within a few samples under noise.
    /// 200 samples, break at sample 120, then a rise of 0.05 per sample (4.0 over the last 80) against noise SD 0.25.
    func testPlantedBreakIsFoundWithinAFewSamplesUnderNoise() throws {
        var errors = [Double]()
        for seed in 1...20 as ClosedRange<UInt64> {
            var generator = SeededGenerator(seed: seed)
            let positions = (0..<200).map(Double.init)
            let values = positions.map { 10 + 0.05 * max(0, $0 - 120) + generator.nextGaussian(mean: 0, standardDeviation: 0.25) }
            let fit = try XCTUnwrap(ChangePoint.hingeOnset(x: positions, y: values, minSegment: 10))
            XCTAssertLessThanOrEqual(abs(fit.breakIndex - 120), 5, "seed \(seed): break at \(fit.breakIndex)")
            XCTAssertEqual(fit.slope, 0.05, accuracy: 0.01, "seed \(seed)")
            XCTAssertEqual(fit.baseline, 10, accuracy: 0.1, "seed \(seed)")
            XCTAssertGreaterThan(fit.varianceExplained, 0.9)
            XCTAssertGreaterThan(fit.improvementOverLine, 0.5)
            errors.append(Double(abs(fit.breakIndex - 120)))
        }
        XCTAssertLessThanOrEqual(try XCTUnwrap(Stats.median(errors)), 2, "typical error is a sample or two: \(errors)")
        XCTAssertLessThanOrEqual(try XCTUnwrap(Stats.mean(errors)), 2.5)
    }

    func testFlatNoiseAndStraightLinesAreNotMistakenForAnOnset() throws {
        var generator = SeededGenerator(seed: 90)
        let positions = (0..<150).map(Double.init)
        let flat = positions.map { _ in 250 + generator.nextGaussian(mean: 0, standardDeviation: 4) }
        let flatFit = try XCTUnwrap(ChangePoint.hingeOnset(x: positions, y: flat, minSegment: 10))
        XCTAssertLessThan(flatFit.varianceExplained, 0.15, "noise around a constant: the hinge explains almost nothing")
        // A drift that starts at the very beginning: the hinge is no better than one straight line.
        let line = positions.map { 250 + 0.1 * $0 + generator.nextGaussian(mean: 0, standardDeviation: 1) }
        let lineFit = try XCTUnwrap(ChangePoint.hingeOnset(x: positions, y: line, minSegment: 10))
        XCTAssertLessThan(lineFit.improvementOverLine, 0.1)
        XCTAssertLessThan(lineFit.breakIndex, 40, "the best hinge puts the knot near the start")
        // Perfectly constant data: zero everywhere, no division by zero.
        let constant = try XCTUnwrap(ChangePoint.hingeOnset(x: positions, y: [Double](repeating: 7, count: 150), minSegment: 10))
        XCTAssertEqual(constant.slope, 0, accuracy: 1e-12)
        XCTAssertEqual(constant.varianceExplained, 0)
        XCTAssertEqual(constant.improvementOverLine, 0)
    }

    func testMinimumSegmentBoundsTheBreakIndex() throws {
        // The true knot (index 3) is inside the forbidden zone, so the fit must stay within the allowed range.
        let positions = (0..<30).map(Double.init)
        let values = positions.map { 1 + 2 * max(0, $0 - 3) }
        for minimum in [6, 10] {
            let fit = try XCTUnwrap(ChangePoint.hingeOnset(x: positions, y: values, minSegment: minimum))
            XCTAssertGreaterThanOrEqual(fit.breakIndex + 1, minimum)
            XCTAssertGreaterThanOrEqual(30 - 1 - fit.breakIndex, minimum)
        }
        // minSegment below 2 counts as 2: the knot can be no later than index count − 3.
        let late = positions.map { 1 + 2 * max(0, $0 - 28) }
        let fit = try XCTUnwrap(ChangePoint.hingeOnset(x: positions, y: late, minSegment: 0))
        XCTAssertLessThanOrEqual(fit.breakIndex, 27)
        XCTAssertGreaterThanOrEqual(fit.breakIndex, 1)
    }

    func testInvalidInputGivesNil() {
        let positions = (0..<20).map(Double.init)
        let values = positions.map { $0 * 0.5 }
        XCTAssertNil(ChangePoint.hingeOnset(x: positions, y: Array(values.dropLast()), minSegment: 3), "count mismatch")
        XCTAssertNil(ChangePoint.hingeOnset(x: [], y: [], minSegment: 3))
        XCTAssertNil(ChangePoint.hingeOnset(x: [0, 1, 2], y: [0, 1, 2], minSegment: 2), "fewer than 2·minSegment samples")
        XCTAssertNil(ChangePoint.hingeOnset(x: positions, y: values, minSegment: 11))
        XCTAssertNil(ChangePoint.hingeOnset(x: Array(positions.reversed()), y: values, minSegment: 3), "x must ascend")
        var bad = values
        bad[7] = .nan
        XCTAssertNil(ChangePoint.hingeOnset(x: positions, y: bad, minSegment: 3))
        XCTAssertNil(ChangePoint.hingeOnset(x: [Double](repeating: 5, count: 20), y: values, minSegment: 3), "no spread in x")
        XCTAssertNotNil(ChangePoint.hingeOnset(x: [0, 1, 2, 3], y: [0, 0, 1, 2], minSegment: 2))
    }
}
