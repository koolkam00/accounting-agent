import XCTest
@testable import Core

/// Review tests for `ChangePoint`: both searches recomputed inside the test by exhaustive, formula-free methods
/// (segment costs summed directly; one least-squares fit per candidate knot), plus symmetry properties and the
/// behaviour of the suggested penalty on data that carries no noise estimate.
final class ChangePointBruteForceTests: XCTestCase {
    // MARK: - Binary segmentation

    private func cost(_ values: ArraySlice<Double>) -> Double {
        let mean = values.reduce(0, +) / Double(values.count)
        return values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) }
    }

    /// Recursive binary segmentation straight from the definition: try every split, recompute both segment costs
    /// from scratch, keep the best, recurse.
    private func bruteForce(_ x: [Double], _ low: Int, _ high: Int, minSegment: Int, penalty: Double, into found: inout [Int]) {
        guard high - low >= 2 * minSegment else { return }
        let whole = cost(x[low..<high])
        var bestGain = -Double.infinity
        var bestSplit = low
        for split in (low + minSegment)...(high - minSegment) {
            let gain = whole - cost(x[low..<split]) - cost(x[split..<high])
            if gain > bestGain {
                bestGain = gain
                bestSplit = split
            }
        }
        guard bestGain > penalty else { return }
        found.append(bestSplit)
        bruteForce(x, low, bestSplit, minSegment: minSegment, penalty: penalty, into: &found)
        bruteForce(x, bestSplit, high, minSegment: minSegment, penalty: penalty, into: &found)
    }

    private func piecewiseSeries(seed: UInt64) -> [Double] {
        var generator = SeededGenerator(seed: seed)
        var values = [Double]()
        var level = 250.0
        for _ in 0..<(2 + Int(RandomSampling.uniformIndex(below: 4, using: &generator))) {
            level += generator.nextGaussian(mean: 0, standardDeviation: 8)
            let length = 15 + Int(RandomSampling.uniformIndex(below: 60, using: &generator))
            for _ in 0..<length { values.append(level + generator.nextGaussian(mean: 0, standardDeviation: 3)) }
        }
        return values
    }

    func testMatchesExhaustiveSearchOnRandomPiecewiseSeries() {
        var comparisons = 0
        var nonEmpty = 0
        for seed in 1...30 as ClosedRange<UInt64> {
            let series = piecewiseSeries(seed: seed)
            for minSegment in [1, 4, 12] {
                for penalty in [0.5, 20, 150, 900] {
                    var expected = [Int]()
                    bruteForce(series, 0, series.count, minSegment: minSegment, penalty: penalty, into: &expected)
                    let actual = ChangePoint.binarySegmentationMeanShift(series, minSegment: minSegment, penalty: penalty)
                    XCTAssertEqual(actual, expected.sorted(), "seed \(seed), minSegment \(minSegment), penalty \(penalty)")
                    comparisons += 1
                    if !actual.isEmpty { nonEmpty += 1 }
                }
            }
        }
        XCTAssertEqual(comparisons, 360)
        XCTAssertGreaterThan(nonEmpty, 200, "the sweep exercises real detections, not only empty results")
    }

    /// The cost is a sum of squares about segment means, so shifting the series changes nothing, scaling it by
    /// `a` scales every gain by `a²`, and reversing it mirrors the change points (`k → n − k`).
    func testResultIsInvariantToShiftScaleAndReversal() {
        for seed in [3, 8, 21] as [UInt64] {
            let series = piecewiseSeries(seed: seed)
            let reference = ChangePoint.binarySegmentationMeanShift(series, minSegment: 5, penalty: 60)
            XCTAssertFalse(reference.isEmpty, "seed \(seed)")
            XCTAssertEqual(ChangePoint.binarySegmentationMeanShift(series.map { $0 - 1e4 }, minSegment: 5, penalty: 60), reference)
            XCTAssertEqual(ChangePoint.binarySegmentationMeanShift(series.map { -0.01 * $0 }, minSegment: 5, penalty: 60 * 1e-4), reference)
            let mirrored = ChangePoint.binarySegmentationMeanShift(series.reversed(), minSegment: 5, penalty: 60)
            XCTAssertEqual(mirrored.map { series.count - $0 }.sorted(), reference, "seed \(seed)")
            // A larger penalty can only remove change points found at the top of the recursion, never add any.
            var previous = Int.max
            for penalty in [1.0, 10, 100, 1000, 10_000] {
                let found = ChangePoint.binarySegmentationMeanShift(series, minSegment: 5, penalty: penalty).count
                XCTAssertLessThanOrEqual(found, previous)
                previous = found
            }
        }
    }

    // MARK: - Suggested penalty

    /// More than half of the first differences of a noise-free step are zero, so the MAD-based noise estimate is
    /// exactly 0. The suggestion used to be 0 as well — a penalty that accepts any split. It now falls back to
    /// the standard deviation of the differences and still locates the step.
    func testSuggestedPenaltyOnNoiseFreeAndQuantisedSeries() throws {
        let step = [Double](repeating: 240, count: 30) + [Double](repeating: 252, count: 30)
        let stepPenalty = try XCTUnwrap(ChangePoint.suggestedMeanShiftPenalty(for: step))
        // One difference of 12 among 59: Var = (144 − 144/59)/58, σ̂² = Var/2, penalty = 3·σ̂²·ln 60.
        let differenceVariance: Double = (144.0 - 144.0 / 59.0) / 58.0
        let expectedStepPenalty: Double = 3.0 * (differenceVariance / 2.0) * log(60.0)
        XCTAssertEqual(stepPenalty, expectedStepPenalty, accuracy: 1e-9)
        XCTAssertEqual(ChangePoint.binarySegmentationMeanShift(step, minSegment: 5, penalty: stepPenalty), [30])

        // Whole-number cadence that sits on 172 most of the time: the MAD of the differences is 0 here too.
        var generator = SeededGenerator(seed: 17)
        var cadence = [Double]()
        for index in 0..<200 {
            let blip = RandomSampling.uniformIndex(below: 10, using: &generator) == 0 ? 1.0 : 0.0
            cadence.append((index < 120 ? 172 : 176) + blip)
        }
        var differences = [Double]()
        for index in 1..<cadence.count { differences.append(cadence[index] - cadence[index - 1]) }
        XCTAssertEqual(Stats.mad(differences), 0, "the robust estimate has nothing to say about this series")
        let penalty = try XCTUnwrap(ChangePoint.suggestedMeanShiftPenalty(for: cadence))
        XCTAssertGreaterThan(penalty, 0)
        XCTAssertEqual(ChangePoint.binarySegmentationMeanShift(cadence, minSegment: 10, penalty: penalty), [120])
        XCTAssertGreaterThan(ChangePoint.binarySegmentationMeanShift(cadence, minSegment: 10, penalty: 0).count, 1,
                             "a zero penalty would have split on the blips as well")

        // No variation in the differences at all: there is no noise estimate, so there is no suggestion.
        XCTAssertNil(ChangePoint.suggestedMeanShiftPenalty(for: [Double](repeating: 3, count: 40)), "constant")
        XCTAssertNil(ChangePoint.suggestedMeanShiftPenalty(for: (0..<40).map { 5 + 0.5 * Double($0) }), "exact straight line")
        XCTAssertNil(ChangePoint.suggestedMeanShiftPenalty(for: [1e200, -1e200, 1e200, -1e200]), "overflow")
        // On ordinary noisy data the fallback is not involved: the robust formula still applies.
        let noisy = (0..<100).map { _ in generator.nextGaussian(mean: 250, standardDeviation: 6) }
        var noisyDifferences = [Double]()
        for index in 1..<noisy.count { noisyDifferences.append(noisy[index] - noisy[index - 1]) }
        let noisyMad: Double = try XCTUnwrap(Stats.mad(noisyDifferences))
        let sigma: Double = 1.482602218505602 * noisyMad / 2.0.squareRoot()
        let expectedNoisyPenalty: Double = 3.0 * sigma * sigma * log(100.0)
        XCTAssertEqual(try XCTUnwrap(ChangePoint.suggestedMeanShiftPenalty(for: noisy)), expectedNoisyPenalty, accuracy: 1e-9)
        XCTAssertEqual(sigma, 6, accuracy: 1.5)
    }

    // MARK: - Hinge onset

    /// One ordinary least-squares fit of `y ~ [1, max(0, x − x[k])]` per admissible knot, through the QR solver —
    /// no suffix sums, no closed-form slope.
    private func bruteForceHinge(x: [Double], y: [Double], minSegment: Int) -> (knot: Int, sse: Double, baseline: Double, slope: Double)? {
        var best: (knot: Int, sse: Double, baseline: Double, slope: Double)?
        for knot in (minSegment - 1)...(x.count - 1 - minSegment) {
            let rows = x.map { [1, max(0, $0 - x[knot])] }
            guard let beta = Regression.ordinaryLeastSquares(x: rows, y: y),
                  let residuals = Regression.residuals(x: rows, y: y, coefficients: beta) else { continue }
            let sse = residuals.reduce(0) { $0 + $1 * $1 }
            if sse < (best?.sse ?? .infinity) { best = (knot, sse, beta[0], beta[1]) }
        }
        return best
    }

    func testHingeMatchesOneRegressionPerKnotOnRandomData() throws {
        var checked = 0
        for seed in 1...25 as ClosedRange<UInt64> {
            var generator = SeededGenerator(seed: 5000 + seed)
            let count = 30 + Int(RandomSampling.uniformIndex(below: 90, using: &generator))
            var x = [Double]()
            var position = 1000.0                                                  // far from the origin on purpose
            for _ in 0..<count {
                position += 0.2 + generator.nextUniform()
                x.append(position)
            }
            let onset = x[Int(RandomSampling.uniformIndex(below: count, using: &generator))]
            let slope = generator.nextGaussian(mean: 0, standardDeviation: 0.6)
            let y = x.map { 240 + slope * max(0, $0 - onset) + generator.nextGaussian(mean: 0, standardDeviation: 1.5) }
            for minSegment in [2, 5, 9] {
                let expected = try XCTUnwrap(bruteForceHinge(x: x, y: y, minSegment: minSegment))
                let fit = try XCTUnwrap(ChangePoint.hingeOnset(x: x, y: y, minSegment: minSegment))
                XCTAssertEqual(fit.breakIndex, expected.knot, "seed \(seed), minSegment \(minSegment)")
                XCTAssertEqual(fit.breakpoint, x[expected.knot])
                XCTAssertEqual(fit.hingeSSE, expected.sse, accuracy: 1e-7 * max(1, expected.sse))
                XCTAssertEqual(fit.baseline, expected.baseline, accuracy: 1e-7)
                XCTAssertEqual(fit.slope, expected.slope, accuracy: 1e-7)
                // The two comparison models, also by plain regression.
                let line = try XCTUnwrap(Regression.ordinaryLeastSquares(x: x.map { [1, $0 - 1000] }, y: y))
                var lineSSE = 0.0
                for index in x.indices {
                    let residual: Double = y[index] - line[0] - line[1] * (x[index] - 1000)
                    lineSSE += residual * residual
                }
                let constantSSE: Double = cost(y[...])
                XCTAssertEqual(fit.lineSSE, lineSSE, accuracy: 1e-7 * max(1, lineSSE))
                XCTAssertEqual(fit.constantSSE, constantSSE, accuracy: 1e-7 * max(1, constantSSE))
                XCTAssertLessThanOrEqual(fit.hingeSSE, fit.constantSSE + 1e-9, "a hinge with slope 0 is the constant model")
                checked += 1
            }
        }
        XCTAssertEqual(checked, 75)
    }

    /// The fit is unchanged by shifting or rescaling either axis (the knot index stays, the parameters transform).
    func testHingeIsEquivariantUnderChangesOfUnits() throws {
        var generator = SeededGenerator(seed: 77)
        let kilometres = (0..<90).map { 0.25 * Double($0) }
        let contactTime = kilometres.map { 238 + 1.8 * max(0, $0 - 14) + generator.nextGaussian(mean: 0, standardDeviation: 2) }
        let base = try XCTUnwrap(ChangePoint.hingeOnset(x: kilometres, y: contactTime, minSegment: 6))
        XCTAssertEqual(base.breakpoint, 14, accuracy: 1.5)
        let metres = try XCTUnwrap(ChangePoint.hingeOnset(x: kilometres.map { 1000 * $0 + 5e6 }, y: contactTime.map { $0 / 1000 - 3 }, minSegment: 6))
        XCTAssertEqual(metres.breakIndex, base.breakIndex)
        XCTAssertEqual(metres.breakpoint, 1000 * base.breakpoint + 5e6, accuracy: 1e-6)
        XCTAssertEqual(metres.baseline, base.baseline / 1000 - 3, accuracy: 1e-9)
        XCTAssertEqual(metres.slope, base.slope / 1e6, accuracy: 1e-12)
        XCTAssertEqual(metres.varianceExplained, base.varianceExplained, accuracy: 1e-9)
        XCTAssertEqual(metres.improvementOverLine, base.improvementOverLine, accuracy: 1e-7)
        // Residuals of the reported model reproduce the reported error.
        var sse = 0.0
        for index in kilometres.indices {
            let residual: Double = contactTime[index] - base.value(at: kilometres[index])
            sse += residual * residual
        }
        XCTAssertEqual(sse, base.hingeSSE, accuracy: 1e-8 * sse)
    }
}
