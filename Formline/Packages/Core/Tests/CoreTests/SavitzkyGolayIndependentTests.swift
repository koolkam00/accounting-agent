import XCTest
@testable import Core

/// Review tests for the Savitzky–Golay filter: the classical published convolution weights, larger windows
/// against SciPy on a signal of its own, and every output sample recomputed by fitting its window directly.
///
///     j = np.arange(64);  z = np.sin(0.11*j) + 0.2*np.cos(0.53*j + 1.0) + 0.002*j*j
///     signal.savgol_filter(z, 31, 4, deriv=1, delta=1/240, mode='interp')[[0, 1, 15, 31, 32, 48, 62, 63]]   # SciPy 1.18.1
///     signal.savgol_filter(z, 11, 5, mode='interp')[[0, 4, 5, 30, 58, 59, 63]]
///     signal.savgol_filter(z, 9, 4, deriv=2, delta=0.25, mode='interp')[[0, 3, 4, 40, 60, 63]]
final class SavitzkyGolayIndependentTests: XCTestCase {
    private let signal64: [Double] = (0..<64).map { index in
        let j = Double(index)
        return sin(0.11 * j) + 0.2 * cos(0.53 * j + 1.0) + 0.002 * j * j
    }

    /// The filter's weights, read off as its response to a unit impulse far from the edges (reversed, because a
    /// convolution flips them — which matters for the antisymmetric derivative kernels).
    private func kernel(window: Int, order: Int, derivative: Int) -> [Double] {
        var impulse = [Double](repeating: 0, count: 6 * window + 1)
        let centre = 3 * window
        impulse[centre] = 1
        let response = SignalProcessing.savitzkyGolay(impulse, window: window, polynomialOrder: order, derivative: derivative)
        let half = window / 2
        return (-half...half).map { response[centre - $0] }
    }

    /// Savitzky & Golay (1964), Tables I–VI as corrected by Steinier et al. (1972): integer weights over a norm.
    func testKernelsMatchThePublishedTables() {
        let tables: [(window: Int, order: Int, derivative: Int, weights: [Double], norm: Double)] = [
            (5, 2, 0, [-3, 12, 17, 12, -3], 35),
            (5, 3, 0, [-3, 12, 17, 12, -3], 35),                                   // quadratic and cubic smoothing coincide
            (7, 2, 0, [-2, 3, 6, 7, 6, 3, -2], 21),
            (9, 3, 0, [-21, 14, 39, 54, 59, 54, 39, 14, -21], 231),
            (7, 4, 0, [5, -30, 75, 131, 75, -30, 5], 231),                         // quartic/quintic
            (5, 2, 1, [-2, -1, 0, 1, 2], 10),
            (7, 2, 1, [-3, -2, -1, 0, 1, 2, 3], 28),
            (5, 3, 1, [1, -8, 0, 8, -1], 12),                                      // cubic/quartic first derivative
            (7, 3, 1, [22, -67, -58, 0, 58, 67, -22], 252),
            (5, 2, 2, [2, -1, -2, -1, 2], 7),
            (7, 2, 2, [5, 0, -3, -4, -3, 0, 5], 42),
        ]
        for table in tables {
            let actual = kernel(window: table.window, order: table.order, derivative: table.derivative)
            let expected = table.weights.map { $0 / table.norm }
            MathTestSupport.assertEqual(actual, expected, accuracy: 1e-12,
                                        "window \(table.window), order \(table.order), derivative \(table.derivative)")
        }
    }

    func testLargeWindowsMatchScipy() {
        let firstDerivative = SignalProcessing.savitzkyGolay(signal64, window: 31, polynomialOrder: 4, derivative: 1, sampleSpacing: 1.0 / 240)
        let expectedFirst = [23.273796988463367, 25.086857288135512, 13.803663988964184, 1.5309359057629717, 4.076233387060968,
                             63.143894685446945, 70.66205513440211, 67.08968888921682]
        for (index, expected) in zip([0, 1, 15, 31, 32, 48, 62, 63], expectedFirst) {
            XCTAssertEqual(firstDerivative[index], expected, accuracy: 1e-8, "31-point first derivative at \(index)")
        }
        let smoothed = SignalProcessing.savitzkyGolay(signal64, window: 11, polynomialOrder: 5)
        let expectedSmoothed = [0.10734060778726846, 0.2587145872114724, 0.39986955374646416, 1.5690996283632326, 7.012204812260418,
                                7.298258723949287, 8.34417198705519]
        for (index, expected) in zip([0, 4, 5, 30, 58, 59, 63], expectedSmoothed) {
            XCTAssertEqual(smoothed[index], expected, accuracy: 1e-10, "11-point smoothing at \(index)")
        }
        let secondDerivative = SignalProcessing.savitzkyGolay(signal64, window: 9, polynomialOrder: 4, derivative: 2, sampleSpacing: 0.25)
        let expectedSecond = [-0.6949565570604118, 0.7678345625031427, 0.8562430112046742, 1.1041122239261139, -0.2381323400450932, 1.4925859700361295]
        for (index, expected) in zip([0, 3, 4, 40, 60, 63], expectedSecond) {
            XCTAssertEqual(secondDerivative[index], expected, accuracy: 1e-9, "9-point second derivative at \(index)")
        }
    }

    /// The definition, sample by sample: fit a polynomial to the window that covers the sample (the first or last
    /// full window at the edges), in the sample's own time units, and differentiate it there by Horner's rule.
    private func byDirectFit(_ x: [Double], window: Int, order: Int, derivative: Int, spacing: Double) -> [Double]? {
        let half = window / 2
        var output = [Double]()
        for index in x.indices {
            let start = min(max(index - half, 0), x.count - window)
            let origin = Double(index) * spacing
            let rows: [[Double]] = (start..<(start + window)).map { sample in
                let t = Double(sample) * spacing - origin
                return (0...order).map { pow(t, Double($0)) }
            }
            guard let coefficients = Regression.ordinaryLeastSquares(x: rows, y: Array(x[start..<(start + window)])) else { return nil }
            // The d-th derivative at t = 0 is d!·c_d.
            var factorial = 1.0
            for k in stride(from: 2, through: derivative, by: 1) { factorial *= Double(k) }
            output.append(derivative <= order ? factorial * coefficients[derivative] : 0)
        }
        return output
    }

    func testEverySampleEqualsADirectPolynomialFitOfItsWindow() throws {
        var generator = SeededGenerator(seed: 1964)
        let noisy = signal64.map { $0 + generator.nextGaussian(mean: 0, standardDeviation: 0.05) }
        for (window, order) in [(3, 1), (5, 2), (7, 3), (9, 2), (11, 4), (15, 3)] {
            for derivative in 0...2 where derivative <= order {
                let spacing = 1.0 / 120
                let actual = SignalProcessing.savitzkyGolay(noisy, window: window, polynomialOrder: order, derivative: derivative, sampleSpacing: spacing)
                let expected = try XCTUnwrap(byDirectFit(noisy, window: window, order: order, derivative: derivative, spacing: spacing))
                let scale = pow(120, Double(derivative))
                MathTestSupport.assertEqual(actual, expected, accuracy: 1e-8 * scale, "window \(window), order \(order), derivative \(derivative)")
            }
        }
    }

    /// Smoothing weights sum to 1 and are symmetric (no phase shift); derivative weights sum to 0, and the first
    /// derivative of the ramp `x[i] = i·Δt` is 1 everywhere, edges included, for any spacing.
    func testKernelMomentsAndSpacing() {
        for (window, order) in [(5, 2), (7, 3), (11, 2), (21, 5)] {
            let smoothing = kernel(window: window, order: order, derivative: 0)
            XCTAssertEqual(smoothing.reduce(0, +), 1, accuracy: 1e-12)
            for offset in 0..<(window / 2) { XCTAssertEqual(smoothing[offset], smoothing[window - 1 - offset], accuracy: 1e-12) }
            let slope = kernel(window: window, order: order, derivative: 1)
            XCTAssertEqual(slope.reduce(0, +), 0, accuracy: 1e-12)
            for offset in 0..<(window / 2) { XCTAssertEqual(slope[offset], -slope[window - 1 - offset], accuracy: 1e-12) }
            for spacing in [1.0 / 240, 0.5, 3] {
                let ramp = (0..<(window + 6)).map { Double($0) * spacing }
                let derivative = SignalProcessing.savitzkyGolay(ramp, window: window, polynomialOrder: order, derivative: 1, sampleSpacing: spacing)
                MathTestSupport.assertEqual(derivative, [Double](repeating: 1, count: ramp.count), accuracy: 1e-9, "window \(window), spacing \(spacing)")
            }
        }
        // centralDifference is the 3-point, first-order Savitzky–Golay derivative in the interior.
        let values = signal64
        let central = SignalProcessing.centralDifference(values, dt: 0.25)
        let savitzky = SignalProcessing.savitzkyGolay(values, window: 3, polynomialOrder: 1, derivative: 1, sampleSpacing: 0.25)
        for index in 1..<(values.count - 1) { XCTAssertEqual(central[index], savitzky[index], accuracy: 1e-12) }
    }
}
