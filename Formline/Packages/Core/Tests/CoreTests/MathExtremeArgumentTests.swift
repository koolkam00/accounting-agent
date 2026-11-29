import XCTest
@testable import Core

/// Review tests: arguments at the edge of what the types allow must give the documented fallback, never a trap
/// and never a "fit" made of NaN.
final class MathExtremeArgumentTests: XCTestCase {
    private let ramp = (0..<40).map { 250 + 0.5 * Double($0) }

    func testAbsurdMinimumSegmentsDoNotOverflow() {
        XCTAssertEqual(ChangePoint.binarySegmentationMeanShift(ramp, minSegment: .max, penalty: 0), [])
        XCTAssertEqual(ChangePoint.binarySegmentationMeanShift(ramp, minSegment: .max / 2 + 1, penalty: 0), [])
        XCTAssertEqual(ChangePoint.binarySegmentationMeanShift(ramp, minSegment: .min, penalty: 1e9), [])
        XCTAssertNil(ChangePoint.hingeOnset(x: ramp, y: ramp, minSegment: .max))
        XCTAssertNil(ChangePoint.hingeOnset(x: ramp, y: ramp, minSegment: .max / 2 + 1))
        XCTAssertNotNil(ChangePoint.hingeOnset(x: ramp, y: ramp, minSegment: .min))
        // The boundary itself: 40 samples allow minSegment 20 and not 21.
        XCTAssertNotNil(ChangePoint.hingeOnset(x: ramp, y: ramp, minSegment: 20))
        XCTAssertNil(ChangePoint.hingeOnset(x: ramp, y: ramp, minSegment: 21))
        let step = [Double](repeating: 0, count: 20) + [Double](repeating: 9, count: 20)
        XCTAssertEqual(ChangePoint.binarySegmentationMeanShift(step, minSegment: 20, penalty: 1), [20])
        XCTAssertEqual(ChangePoint.binarySegmentationMeanShift(step, minSegment: 21, penalty: 1), [])
        XCTAssertEqual(ChangePoint.binarySegmentationMeanShift(Array(step.dropLast()), minSegment: 20, penalty: 1), [], "39 samples")
    }

    /// Values whose squares overflow used to come back as a `HingeFit` with a NaN baseline, an error of 0 and
    /// therefore `varianceExplained == 1`. There is no honest fit to report.
    func testHingeNeverReturnsNonFiniteNumbers() {
        var generator = SeededGenerator(seed: 300)
        var returned = 0
        for magnitude in [1e-300, 1e-150, 1.0, 1e100, 1e150, 1e200, 1e300] {
            for spacing in [1e-200, 1.0, 1e150] {
                let x = (0..<12).map { spacing * Double($0) }
                let y = (0..<12).map { _ in magnitude * generator.nextGaussian() }
                guard let fit = ChangePoint.hingeOnset(x: x, y: y, minSegment: 2) else { continue }
                returned += 1
                for number in [fit.baseline, fit.slope, fit.breakpoint, fit.hingeSSE, fit.lineSSE, fit.constantSSE,
                               fit.varianceExplained, fit.improvementOverLine, fit.value(at: x[11])] {
                    XCTAssertTrue(number.isFinite, "\(number) for magnitude \(magnitude), spacing \(spacing)")
                }
                XCTAssertLessThanOrEqual(fit.hingeSSE, fit.constantSSE * (1 + 1e-9))
            }
        }
        XCTAssertGreaterThanOrEqual(returned, 9, "ordinary magnitudes are still fitted")
        let huge = (0..<12).map { _ in 1e300 * generator.nextGaussian() }
        XCTAssertNil(ChangePoint.hingeOnset(x: (0..<12).map(Double.init), y: huge, minSegment: 2))
    }

    func testSavitzkyGolayFallsBackWhenTheResultOverflows() {
        let values = ramp.map { $0 * 1e150 }
        let zeros = [Double](repeating: 0, count: values.count)
        XCTAssertEqual(SignalProcessing.savitzkyGolay(values, window: 5, polynomialOrder: 2, derivative: 1, sampleSpacing: 1e-300), zeros)
        XCTAssertEqual(SignalProcessing.savitzkyGolay(values, window: 5, polynomialOrder: 2, derivative: 2, sampleSpacing: 1e-100), zeros)
        // Smoothing overflows only where the weights extrapolate: the first sample of a 5-point quadratic is
        // (31·x₀ + 9·x₁ − 3·x₂ − 5·x₃ + 3·x₄)/35, which exceeds the largest Double for x₀ = −x₃ = max.
        var top = ramp
        top[0] = Double.greatestFiniteMagnitude
        top[3] = -Double.greatestFiniteMagnitude
        XCTAssertEqual(SignalProcessing.savitzkyGolay(top, window: 5, polynomialOrder: 2), top, "smoothing falls back to the input")
        // In the interior the same samples smooth to finite values, so nothing is withheld there.
        var middle = ramp
        middle[20] = 1.7e308
        middle[21] = -1.7e308
        XCTAssertTrue(SignalProcessing.savitzkyGolay(middle, window: 7, polynomialOrder: 3).allSatisfy(\.isFinite))
        // Large but representable results are still returned.
        let scaled = SignalProcessing.savitzkyGolay(values, window: 5, polynomialOrder: 2, derivative: 1, sampleSpacing: 1e-100)
        XCTAssertTrue(scaled.allSatisfy { $0.isFinite && $0 > 0 })
        XCTAssertEqual(scaled[10], 0.5e250, accuracy: 1e240)
    }

    /// Fuzz: every regression entry point either declines (nil) or returns finite numbers, whatever the scale
    /// of the data (1e-300 … 1e300 in either the design or the response).
    func testRegressionNeverReturnsNonFiniteNumbers() {
        var generator = SeededGenerator(seed: 301)
        let magnitudes = [1e-300, 1e-150, 1e-20, 1.0, 1e20, 1e150, 1e300]
        var fits = 0
        for _ in 0..<1500 {
            let rows = 3 + Int(RandomSampling.uniformIndex(below: 8, using: &generator))
            let columns = 1 + Int(RandomSampling.uniformIndex(below: 3, using: &generator))
            let designScale = magnitudes[Int(RandomSampling.uniformIndex(below: 7, using: &generator))]
            let responseScale = magnitudes[Int(RandomSampling.uniformIndex(below: 7, using: &generator))]
            let x: [[Double]] = (0..<rows).map { _ in (0..<columns).map { $0 == 0 ? 1 : designScale * generator.nextGaussian() } }
            let y = (0..<rows).map { _ in responseScale * generator.nextGaussian() }
            if let ordinary = Regression.ordinaryLeastSquares(x: x, y: y) {
                XCTAssertTrue(ordinary.allSatisfy(\.isFinite))
            }
            if let fit = Regression.huber(x: x, y: y) {
                fits += 1
                XCTAssertTrue(fit.coefficients.allSatisfy(\.isFinite), "\(designScale) \(responseScale)")
                XCTAssertTrue(fit.scale.isFinite && fit.scale >= 0)
                XCTAssertTrue(fit.weights.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 1 })
            }
            if let penalty = ChangePoint.suggestedMeanShiftPenalty(for: y) {
                XCTAssertTrue(penalty.isFinite && penalty > 0)
            }
            XCTAssertTrue(ChangePoint.binarySegmentationMeanShift(y, minSegment: 1, penalty: 0).allSatisfy { $0 > 0 && $0 < rows })
        }
        XCTAssertGreaterThan(fits, 1000)
    }
}
