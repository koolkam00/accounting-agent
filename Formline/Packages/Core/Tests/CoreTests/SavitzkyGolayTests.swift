import XCTest
@testable import Core

/// Reference values: SciPy 1.18.1 on the first 21 samples of `MathTestSupport.filterInput` (called `sg` below).
///
///     signal.savgol_filter(sg, 7, 2, mode='interp')
///     signal.savgol_filter(sg, 7, 2, deriv=1, delta=1/120, mode='interp')
///     signal.savgol_filter(sg, 9, 3, deriv=2, delta=0.5, mode='interp')
///     signal.savgol_filter(sg, 5, 3, mode='interp')
///     signal.savgol_filter(sg, 21, 3, mode='interp')        # window == length
///     signal.savgol_coeffs(5, 2)                            # [-3, 12, 17, 12, -3] / 35
final class SavitzkyGolayTests: XCTestCase {
    private let input = Array(MathTestSupport.filterInput.prefix(21))

    func testSmoothingMatchesScipyIncludingInterpolatedEdges() {
        let window7 = [0.39463571428571503, 0.2418357142857145, 0.22339999999999993, 0.33932857142857176, 0.6364619047619053,
                       1.0639619047619058, 1.350919047619049, 1.3924619047619062, 1.2211095238095249, 0.9198380952380961, 0.7775904761904769,
                       0.8109142857142865, 0.9477857142857151, 0.9575714285714294, 0.7333523809523816, 0.2961238095238098, -0.14038095238095244,
                       -0.4102619047619051, -0.451214285714285, -0.3051357142857133, 0.02797380952381101]
        MathTestSupport.assertEqual(SignalProcessing.savitzkyGolay(input, window: 7, polynomialOrder: 2), window7, accuracy: 1e-11)
        let window5 = [0.366302857142858, 0.32458857142857167, 0.20201714285714295, 0.27290000000000003, 0.6251285714285717,
                       1.0674342857142862, 1.4051514285714293, 1.4605742857142867, 1.2028885714285722, 0.9101828571428576, 0.7019885714285717,
                       0.7793771428571432, 0.951591428571429, 1.0523714285714292, 0.7721542857142861, 0.28644000000000014, -0.1881028571428573,
                       -0.44190571428571457, -0.4335485714285717, -0.2582342857142867, -0.0017914285714301648]
        MathTestSupport.assertEqual(SignalProcessing.savitzkyGolay(input, window: 5, polynomialOrder: 3), window5, accuracy: 1e-11)
    }

    func testFirstDerivativeMatchesScipy() {
        let expected = [-26.397857142857223, -10.274142857142905, 5.8495714285714095, 21.973285714285684, 28.560857142857085,
                        27.72557142857134, 14.381999999999886, -0.989571428571546, -13.144285714285822, -14.073000000000082,
                        -8.07214285714293, -2.42442857142864, -5.687142857142938, -16.791428571428657, -28.123285714285778,
                        -36.18942857142859, -30.143142857142845, -16.136142857142826, 6.307571428571452, 28.75128571428576, 51.19500000000007]
        let actual = SignalProcessing.savitzkyGolay(input, window: 7, polynomialOrder: 2, derivative: 1, sampleSpacing: 1.0 / 120)
        MathTestSupport.assertEqual(actual, expected, accuracy: 1e-9)
    }

    func testSecondDerivativeMatchesScipy() {
        let expected = [1.6650493506493491, 1.268497835497835, 0.8719463203463205, 0.47539480519480626, 0.07884329004329022,
                        -0.2218571428571425, -0.46959480519480484, -0.4587783549783547, -0.19882943722943688, 0.061095238095238424,
                        0.19074025974026013, 0.030650216450216816, -0.2277766233766231, -0.37321904761904734, -0.3088874458874457,
                        -0.03275151515151506, 0.33152900432900434, 0.6797694083694061, 1.0280098124098096, 1.3762502164502126, 1.724490620490616]
        let actual = SignalProcessing.savitzkyGolay(input, window: 9, polynomialOrder: 3, derivative: 2, sampleSpacing: 0.5)
        MathTestSupport.assertEqual(actual, expected, accuracy: 1e-10)
    }

    func testWindowEqualToLengthMatchesScipy() {
        let expected = [-0.05611650668172095, 0.27204622623753305, 0.5390475814041051, 0.7490044184902326, 0.9060335971681527,
                        1.0142519771101026, 1.0777764179883191, 1.1007237794750404, 1.087210921242503, 1.0413547029629437, 0.9672719843085852,
                        0.8690796249517106, 0.7508944845645106, 0.6168334228192378, 0.4710132993881311, 0.3175509739434254, 0.16056330615735873,
                        0.004167155702168156, -0.14752061774990807, -0.2903831545266337, -0.4203035949557715]
        MathTestSupport.assertEqual(SignalProcessing.savitzkyGolay(input, window: 21, polynomialOrder: 3), expected, accuracy: 1e-10)
    }

    /// The textbook 5-point quadratic smoothing weights, read off the filter's impulse response.
    func testImpulseResponseGivesTheClassicCoefficients() {
        var impulse = [Double](repeating: 0, count: 21)
        impulse[10] = 1
        let response = SignalProcessing.savitzkyGolay(impulse, window: 5, polynomialOrder: 2)
        MathTestSupport.assertEqual(Array(response[8...12]), [-3.0 / 35, 12.0 / 35, 17.0 / 35, 12.0 / 35, -3.0 / 35], accuracy: 1e-13)
        XCTAssertEqual(response[7], 0, accuracy: 1e-13)
        XCTAssertEqual(response[13], 0, accuracy: 1e-13)
    }

    /// Invariant: Savitzky–Golay reproduces polynomials of its order exactly — values and derivatives, edges included.
    func testReproducesPolynomialsOfItsOrderExactlyIncludingDerivatives() {
        let spacing = 1.0 / 240
        let times = (0..<60).map { Double($0) * spacing }
        // p(t) = 2 − 30t + 400t² − 900t³ ; p′ = −30 + 800t − 2700t² ; p″ = 800 − 5400t
        let values = times.map { 2 - 30 * $0 + 400 * $0 * $0 - 900 * $0 * $0 * $0 }
        let first = times.map { -30 + 800 * $0 - 2700 * $0 * $0 }
        let second = times.map { 800 - 5400 * $0 }
        for (window, order) in [(5, 3), (9, 3), (11, 4), (15, 5)] {
            let label = "window \(window), order \(order)"
            MathTestSupport.assertEqual(SignalProcessing.savitzkyGolay(values, window: window, polynomialOrder: order), values, accuracy: 1e-10, label)
            MathTestSupport.assertEqual(SignalProcessing.savitzkyGolay(values, window: window, polynomialOrder: order, derivative: 1, sampleSpacing: spacing),
                                        first, accuracy: 1e-7, label)
            MathTestSupport.assertEqual(SignalProcessing.savitzkyGolay(values, window: window, polynomialOrder: order, derivative: 2, sampleSpacing: spacing),
                                        second, accuracy: 1e-4, label)
        }
        // A quadratic filter on a quadratic: exact too.
        let parabola = times.map { 5 + 3 * $0 - 70 * $0 * $0 }
        MathTestSupport.assertEqual(SignalProcessing.savitzkyGolay(parabola, window: 7, polynomialOrder: 2, derivative: 1, sampleSpacing: spacing),
                                    times.map { 3 - 140 * $0 }, accuracy: 1e-8)
        // Third derivative of the cubic is the constant −5400.
        let third = SignalProcessing.savitzkyGolay(values, window: 9, polynomialOrder: 3, derivative: 3, sampleSpacing: spacing)
        MathTestSupport.assertEqual(third, [Double](repeating: -5400, count: values.count), accuracy: 0.05)
    }

    func testSymmetricFilterDoesNotShiftAPeak() throws {
        let values = (0..<41).map { index -> Double in
            let offset = Double(index - 20)
            return exp(-offset * offset / 30)
        }
        let smoothed = SignalProcessing.savitzkyGolay(values, window: 7, polynomialOrder: 2)
        XCTAssertEqual(try XCTUnwrap(smoothed.indices.max { smoothed[$0] < smoothed[$1] }), 20)
        for offset in 1...10 { XCTAssertEqual(smoothed[20 - offset], smoothed[20 + offset], accuracy: 1e-12) }
        let slope = SignalProcessing.savitzkyGolay(values, window: 7, polynomialOrder: 2, derivative: 1)
        XCTAssertEqual(slope[20], 0, accuracy: 1e-12, "zero slope exactly at the peak")
        XCTAssertGreaterThan(slope[19], 0)
        XCTAssertLessThan(slope[21], 0)
    }

    func testSmoothingReducesNoiseAndDerivativeBeatsCentralDifference() throws {
        var generator = SeededGenerator(seed: 808)
        let spacing = 1.0 / 240
        let times = (0..<480).map { Double($0) * spacing }
        let clean = times.map { 0.05 * sin(2 * Double.pi * 3 * $0) }
        let velocity = times.map { 0.05 * 2 * Double.pi * 3 * cos(2 * Double.pi * 3 * $0) }
        let noisy = clean.map { $0 + generator.nextGaussian(mean: 0, standardDeviation: 0.004) }
        func rms(_ a: [Double], _ b: [Double]) -> Double {
            (zip(a, b).reduce(0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) } / Double(a.count)).squareRoot()
        }
        let smoothed = SignalProcessing.savitzkyGolay(noisy, window: 11, polynomialOrder: 3)
        XCTAssertLessThan(rms(smoothed, clean), 0.6 * rms(noisy, clean))
        let savitzkyVelocity = SignalProcessing.savitzkyGolay(noisy, window: 11, polynomialOrder: 3, derivative: 1, sampleSpacing: spacing)
        let differenceVelocity = SignalProcessing.centralDifference(noisy, dt: spacing)
        XCTAssertLessThan(rms(savitzkyVelocity, velocity), 0.5 * rms(differenceVelocity, velocity))
    }

    /// "Window must be odd and > polynomialOrder; otherwise return the input (derivative 0) or zeros (derivative > 0)."
    func testInvalidSettingsFallBackToInputOrZeros() {
        let zeros = [Double](repeating: 0, count: input.count)
        let invalid: [(window: Int, order: Int, spacing: Double, why: String)] = [
            (6, 2, 1, "even window"), (3, 3, 1, "window equal to order"), (3, 5, 1, "window below order"),
            (0, 0, 1, "zero window"), (-5, 2, 1, "negative window"), (5, -1, 1, "negative order"),
            (23, 2, 1, "window longer than the series"),
        ]
        for entry in invalid {
            XCTAssertFalse(SignalProcessing.savitzkyGolayIsApplicable(count: input.count, window: entry.window, polynomialOrder: entry.order,
                                                                      sampleSpacing: entry.spacing), entry.why)
            XCTAssertEqual(SignalProcessing.savitzkyGolay(input, window: entry.window, polynomialOrder: entry.order, sampleSpacing: entry.spacing),
                           input, entry.why)
            XCTAssertEqual(SignalProcessing.savitzkyGolay(input, window: entry.window, polynomialOrder: entry.order, derivative: 1, sampleSpacing: entry.spacing),
                           zeros, entry.why)
            XCTAssertEqual(SignalProcessing.savitzkyGolay(input, window: entry.window, polynomialOrder: entry.order, derivative: 2, sampleSpacing: entry.spacing),
                           zeros, entry.why)
        }
        XCTAssertEqual(SignalProcessing.savitzkyGolay(input, window: 5, polynomialOrder: 2, derivative: -1), zeros, "negative derivative")
        // The spacing only matters for derivatives: smoothing ignores it, a derivative without a usable spacing is refused.
        let smoothed = SignalProcessing.savitzkyGolay(input, window: 5, polynomialOrder: 2)
        for spacing in [0, -0.1, Double.nan, Double.infinity] {
            XCTAssertEqual(SignalProcessing.savitzkyGolay(input, window: 5, polynomialOrder: 2, sampleSpacing: spacing), smoothed)
            XCTAssertEqual(SignalProcessing.savitzkyGolay(input, window: 5, polynomialOrder: 2, derivative: 1, sampleSpacing: spacing), zeros)
            XCTAssertFalse(SignalProcessing.savitzkyGolayIsApplicable(count: 21, window: 5, polynomialOrder: 2, derivative: 1, sampleSpacing: spacing))
            XCTAssertTrue(SignalProcessing.savitzkyGolayIsApplicable(count: 21, window: 5, polynomialOrder: 2, sampleSpacing: spacing))
        }
        XCTAssertFalse(SignalProcessing.savitzkyGolayIsApplicable(count: 21, window: 5, polynomialOrder: 2, derivative: -1))
        XCTAssertTrue(SignalProcessing.savitzkyGolayIsApplicable(count: 21, window: 5, polynomialOrder: 2, derivative: 1))
        XCTAssertTrue(SignalProcessing.savitzkyGolayIsApplicable(count: 5, window: 5, polynomialOrder: 4))
        XCTAssertEqual(SignalProcessing.savitzkyGolay([], window: 5, polynomialOrder: 2), [])
        XCTAssertEqual(SignalProcessing.savitzkyGolay([], window: 5, polynomialOrder: 2, derivative: 1), [])
    }

    func testNonFiniteInputFallsBack() {
        var bad = input
        bad[4] = .nan
        let smoothed = SignalProcessing.savitzkyGolay(bad, window: 5, polynomialOrder: 2)
        XCTAssertEqual(smoothed.filter(\.isNaN).count, 1, "returned unchanged")
        XCTAssertEqual(SignalProcessing.savitzkyGolay(bad, window: 5, polynomialOrder: 2, derivative: 1), [Double](repeating: 0, count: bad.count))
    }

    func testDerivativeAbovePolynomialOrderIsZeroAndTrivialWindowsWork() {
        XCTAssertEqual(SignalProcessing.savitzkyGolay(input, window: 5, polynomialOrder: 2, derivative: 3), [Double](repeating: 0, count: input.count))
        MathTestSupport.assertEqual(SignalProcessing.savitzkyGolay(input, window: 1, polynomialOrder: 0), input, accuracy: 1e-15)
        // Order 0 is a moving average in the interior.
        let average = SignalProcessing.savitzkyGolay(input, window: 3, polynomialOrder: 0)
        XCTAssertEqual(average[5], (input[4] + input[5] + input[6]) / 3, accuracy: 1e-13)
        XCTAssertEqual(average[0], (input[0] + input[1] + input[2]) / 3, accuracy: 1e-13, "edge = the first window's fitted constant")
        // window == order + 1 interpolates the data exactly.
        MathTestSupport.assertEqual(SignalProcessing.savitzkyGolay(input, window: 5, polynomialOrder: 4), input, accuracy: 1e-10)
    }

    // MARK: - centralDifference

    func testCentralDifferenceIsExactForQuadraticsInTheInterior() {
        let dt = 0.25
        let values = (0..<9).map { index -> Double in
            let t = Double(index) * dt
            return 1 + 2 * t + 3 * t * t
        }
        let derivative = SignalProcessing.centralDifference(values, dt: dt)
        XCTAssertEqual(derivative.count, values.count)
        for index in 1..<8 {
            XCTAssertEqual(derivative[index], 2 + 6 * Double(index) * dt, accuracy: 1e-12)
        }
        // One-sided first-order ends (numpy.gradient's default): (x[1] − x[0]) / dt.
        XCTAssertEqual(derivative[0], (values[1] - values[0]) / dt, accuracy: 1e-12)
        XCTAssertEqual(derivative[8], (values[8] - values[7]) / dt, accuracy: 1e-12)
    }

    func testCentralDifferenceHandComputedExampleAndLines() {
        // numpy.gradient([1, 4, 9, 16, 25], 0.5) = [6, 8, 12, 16, 18]
        XCTAssertEqual(SignalProcessing.centralDifference([1, 4, 9, 16, 25], dt: 0.5), [6, 8, 12, 16, 18])
        let line = (0..<6).map { 3 - 0.5 * Double($0) }
        MathTestSupport.assertEqual(SignalProcessing.centralDifference(line, dt: 0.1), [Double](repeating: -5, count: 6), accuracy: 1e-12)
        XCTAssertEqual(SignalProcessing.centralDifference([2, 5], dt: 1), [3, 3])
    }

    func testCentralDifferenceEdgeCases() {
        XCTAssertEqual(SignalProcessing.centralDifference([], dt: 1), [])
        XCTAssertEqual(SignalProcessing.centralDifference([7], dt: 1), [0])
        XCTAssertEqual(SignalProcessing.centralDifference([1, 2, 3], dt: 0), [0, 0, 0])
        XCTAssertEqual(SignalProcessing.centralDifference([1, 2, 3], dt: -1), [0, 0, 0])
        XCTAssertEqual(SignalProcessing.centralDifference([1, 2, 3], dt: .nan), [0, 0, 0])
    }
}
