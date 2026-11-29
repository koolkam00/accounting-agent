import XCTest
@testable import Core

/// Review tests: the Butterworth design and the zero-phase pass re-derived by routes the implementation does not
/// take — a hand calculation, pole mapping through the bilinear transform, one high-order direct-form recursion
/// warmed up on a long constant run, and SciPy's transfer-function (`b, a`) form on a signal of its own:
///
///     i = np.arange(40);  x = np.sin(0.13*i) + 0.3*np.cos(0.71*i + 0.2) + 0.01*i
///     b, a = signal.butter(2, 6/(240/2));  signal.filtfilt(b, a, x)        # SciPy 1.18.1
///     b, a = signal.butter(4, 8/(120/2));  signal.filtfilt(b, a, x)
final class ButterworthIndependentTests: XCTestCase {
    private let signal40: [Double] = (0..<40).map { index in
        let i = Double(index)
        return sin(0.13 * i) + 0.3 * cos(0.71 * i + 0.2) + 0.01 * i
    }

    // MARK: - Design

    /// Order 2, 6 Hz at 240 fps, worked by hand:
    ///   K = tan(π·6/240) = tan(4.5°) = 0.0787017068,  K² = 0.0061939587,  √2·K = 0.1113010215
    ///   D = 1 + √2·K + K² = 1.1174949802
    ///   b0 = K²/D = 0.0055427172,  b1 = 2·b0,  b2 = b0
    ///   a1 = 2·(K² − 1)/D = −1.7786317778,  a2 = (1 − √2·K + K²)/D = 0.8008026467
    /// (the same numbers `scipy.signal.butter(2, 0.05)` prints).
    func testOrder2BiquadMatchesHandComputation() throws {
        let sections = SignalProcessing.butterworthLowPassSections(order: 2, cutoffHz: 6, sampleRateHz: 240)
        XCTAssertEqual(sections.count, 1)
        let biquad = try XCTUnwrap(sections.first)
        XCTAssertEqual(biquad.b0, 0.0055427172, accuracy: 5e-11)
        XCTAssertEqual(biquad.b1, 0.0110854344, accuracy: 5e-11)
        XCTAssertEqual(biquad.b2, 0.0055427172, accuracy: 5e-11)
        XCTAssertEqual(biquad.a1, -1.7786317778, accuracy: 5e-11)
        XCTAssertEqual(biquad.a2, 0.8008026467, accuracy: 5e-11)
        // The denominator's roots are the poles: |z|² = a2 and Re z = −a1/2, a stable complex pair.
        XCTAssertLessThan(biquad.a2, 1)
        XCTAssertLessThan(biquad.a1 * biquad.a1, 4 * biquad.a2, "complex-conjugate poles")
    }

    /// Denominator `(a1, a2)` of every section, from first principles: the analogue Butterworth poles
    /// `p = exp(jπ(2k + n + 1)/(2n))` are scaled by `Ωc = tan(π·fc/fs)` and mapped by `z = (1 + Ωc·p)/(1 − Ωc·p)`.
    /// A conjugate pair gives `z² − 2·Re(z)·z + |z|²`; the real pole of an odd order gives `z − Re(z)`.
    private func denominatorsByPoleMapping(order: Int, ratio: Double) -> [(a1: Double, a2: Double)] {
        let omega = tan(Double.pi * ratio)
        var result = [(a1: Double, a2: Double)]()
        for k in 0..<order {
            let theta = Double.pi * Double(2 * k + order + 1) / Double(2 * order)
            let pole = (re: cos(theta), im: sin(theta))
            guard pole.im > 1e-9 || abs(pole.im) <= 1e-9 else { continue }     // keep one of each conjugate pair
            let numerator = (re: 1 + omega * pole.re, im: omega * pole.im)
            let denominator = (re: 1 - omega * pole.re, im: -omega * pole.im)
            let scale = denominator.re * denominator.re + denominator.im * denominator.im
            let z = (re: (numerator.re * denominator.re + numerator.im * denominator.im) / scale,
                     im: (numerator.im * denominator.re - numerator.re * denominator.im) / scale)
            if abs(pole.im) <= 1e-9 {
                result.append((-z.re, 0))
            } else {
                result.append((-2 * z.re, z.re * z.re + z.im * z.im))
            }
        }
        return result
    }

    func testSectionsMatchPolesMappedThroughTheBilinearTransform() {
        for order in 1...8 {
            for ratio in [0.01, 0.025, 0.05, 0.1, 0.25, 0.45] {
                let expected = denominatorsByPoleMapping(order: order, ratio: ratio).sorted { $0.a2 < $1.a2 }
                let sections = SignalProcessing.butterworthLowPassSections(order: order, cutoffHz: ratio * 240, sampleRateHz: 240)
                    .sorted { $0.a2 < $1.a2 }
                XCTAssertEqual(sections.count, expected.count, "order \(order)")
                for (section, reference) in zip(sections, expected) {
                    XCTAssertEqual(section.a1, reference.a1, accuracy: 1e-12, "a1, order \(order), ratio \(ratio)")
                    XCTAssertEqual(section.a2, reference.a2, accuracy: 1e-12, "a2, order \(order), ratio \(ratio)")
                    // Low-pass numerator: every zero at z = −1, scaled to unit gain at DC.
                    if reference.a2 == 0 {
                        XCTAssertEqual(section.b0, (1 + reference.a1) / 2, accuracy: 1e-12)
                        XCTAssertEqual(section.b1, section.b0, accuracy: 1e-15)
                        XCTAssertEqual(section.b2, 0)
                    } else {
                        XCTAssertEqual(section.b0, (1 + reference.a1 + reference.a2) / 4, accuracy: 1e-12)
                        XCTAssertEqual(section.b1, 2 * section.b0, accuracy: 1e-15)
                        XCTAssertEqual(section.b2, section.b0, accuracy: 1e-15)
                    }
                    XCTAssertLessThan(reference.a2, 1, "poles inside the unit circle")
                }
            }
        }
    }

    // MARK: - filtfilt against references

    func testFiltFiltMatchesScipyTransferFunctionForm() {
        let order2 = [0.3170491296507188, 0.3872195485777197, 0.45522868122370824, 0.520612949507738, 0.5827919009315816,
                      0.6410183443050291, 0.6943739488044804, 0.741830651269333, 0.782365315389575, 0.8150879639754733,
                      0.8393357186872338, 0.8546993344974105, 0.8609798249758485, 0.858104391047235, 0.8460484050644053,
                      0.8248051287555469, 0.7944196491970896, 0.755070415201793, 0.7071567808736966, 0.6513462180658567,
                      0.5885526706593339, 0.5198493135747468, 0.44634941295714925, 0.3691033788645123, 0.2890515242971731,
                      0.20704465990548565, 0.12391171342375636, 0.04053099959557976, -0.042139505777332616, -0.12309689437684693,
                      -0.20138448491607097, -0.2762020726645145, -0.3469868791883908, -0.41342883788741885, -0.47541315851767213,
                      -0.5329155663166553, -0.5858955583477051, -0.6342308621882218, -0.6777131118311155, -0.7160918282262168]
        let order4 = [0.29575787320723806, 0.3414805925711459, 0.3922461591945367, 0.45305109927531223, 0.5263983446924346,
                      0.6116817890611328, 0.7053170677137198, 0.8015653829161283, 0.8937976955029411, 0.9758172238160161,
                      1.0428572589116212, 1.0920075862492042, 1.1220454459097873, 1.1328652941903659, 1.124825490548634,
                      1.0983111968665717, 1.0536673034515656, 0.9914557022546577, 0.9128324893875657, 0.819794929340928,
                      0.7151312755446189, 0.6020720870780928, 0.4838036507193664, 0.36307982873147604, 0.24211911793979582,
                      0.12282277375508621, 0.007172722316835342, -0.10244537103836776, -0.203237336024811, -0.2924204268678252,
                      -0.3679711338727144, -0.42942799633887235, -0.4784106798475364, -0.5185948750960938, -0.5550742162428494,
                      -0.5932647735073592, -0.6376721601087258, -0.6908835610821847, -0.7530608404512898, -0.8220432807874865]
        // 6 Hz at 240 fps puts the poles close to z = 1, where a transfer-function recursion loses a few digits.
        MathTestSupport.assertEqual(SignalProcessing.butterworthLowPassFiltFilt(signal40, cutoffHz: 6, sampleRateHz: 240), order2, accuracy: 1e-9)
        MathTestSupport.assertEqual(SignalProcessing.butterworthLowPassFiltFilt(signal40, cutoffHz: 8, sampleRateHz: 120, order: 4), order4, accuracy: 1e-9)
    }

    /// `y[n] = Σ b[k]·x[n−k] − Σ a[k]·y[n−k]` from rest: one recursion of the full order, nothing cascaded.
    private func differenceEquation(b: [Double], a: [Double], _ x: [Double]) -> [Double] {
        var y = [Double](repeating: 0, count: x.count)
        for n in x.indices {
            var value = 0.0
            for k in b.indices where n - k >= 0 { value += b[k] * x[n - k] }
            for k in 1..<a.count where n - k >= 0 { value -= a[k] * y[n - k] }
            y[n] = value
        }
        return y
    }

    private func multiplied(_ p: [Double], _ q: [Double]) -> [Double] {
        var product = [Double](repeating: 0, count: p.count + q.count - 1)
        for i in p.indices { for j in q.indices { product[i + j] += p[i] * q[j] } }
        return product
    }

    /// Independent filtfilt: design by pole mapping, multiply the sections out to one polynomial pair, pad by odd
    /// reflection, and reach each pass's steady state the slow way — by first feeding the recursion a long run of
    /// the pass's first sample — instead of solving for initial conditions.
    private func referenceFiltFilt(_ x: [Double], order: Int, ratio: Double) -> [Double] {
        var b = [1.0]
        var a = [1.0]
        for section in denominatorsByPoleMapping(order: order, ratio: ratio) {
            if section.a2 == 0 {
                b = multiplied(b, [(1 + section.a1) / 2, (1 + section.a1) / 2])
                a = multiplied(a, [1, section.a1])
            } else {
                let gain = (1 + section.a1 + section.a2) / 4
                b = multiplied(b, [gain, 2 * gain, gain])
                a = multiplied(a, [1, section.a1, section.a2])
            }
        }
        let pad = 3 * (order + 1)
        var extended = [Double]()
        for offset in stride(from: pad, through: 1, by: -1) { extended.append(2 * x[0] - x[offset]) }
        extended += x
        for offset in 1...pad { extended.append(2 * x[x.count - 1] - x[x.count - 1 - offset]) }
        let warmUp = 3000
        func pass(_ input: [Double]) -> [Double] {
            Array(differenceEquation(b: b, a: a, [Double](repeating: input[0], count: warmUp) + input).dropFirst(warmUp))
        }
        let forward = pass(extended)
        let backward = pass(forward.reversed())
        return Array(backward.reversed()[pad..<(pad + x.count)])
    }

    func testFiltFiltMatchesAnIndependentDirectFormImplementation() {
        var generator = SeededGenerator(seed: 4242)
        var walk = [Double]()
        var level = 0.0
        for index in 0..<160 {
            level += 0.2 * generator.nextGaussian()
            walk.append(level + sin(Double(index) * 0.3) + 0.5 * generator.nextGaussian())
        }
        for (order, ratio) in [(1, 0.05), (2, 0.05), (2, 0.2), (3, 0.1), (4, 0.0667), (4, 0.3), (6, 0.15), (8, 0.25)] {
            let actual = SignalProcessing.butterworthLowPassFiltFilt(walk, cutoffHz: ratio * 120, sampleRateHz: 120, order: order)
            let expected = referenceFiltFilt(walk, order: order, ratio: ratio)
            XCTAssertNotEqual(actual, walk, "order \(order) at ratio \(ratio) must filter")
            MathTestSupport.assertEqual(actual, expected, accuracy: 1e-8, "order \(order), ratio \(ratio)")
        }
        // The shortest inputs each order accepts follow the same reference.
        for order in [1, 2, 4] {
            let shortest = Array(walk.prefix(3 * (order + 1) + 1))
            let actual = SignalProcessing.butterworthLowPassFiltFilt(shortest, cutoffHz: 12, sampleRateHz: 120, order: order)
            MathTestSupport.assertEqual(actual, referenceFiltFilt(shortest, order: order, ratio: 0.1), accuracy: 1e-8, "order \(order)")
        }
    }

    // MARK: - Invariants

    /// Zero phase ⟺ the response to one impulse is symmetric about it. Its sum is the gain at DC (1), and its
    /// DTFT at the cutoff is the −6 dB of two passes.
    func testImpulseResponseIsSymmetricSumsToOneAndIsHalfAtTheCutoff() {
        let count = 801
        let centre = 400
        for (order, ratio) in [(2, 0.05), (4, 0.05), (3, 0.1), (2, 0.2)] {
            var impulse = [Double](repeating: 0, count: count)
            impulse[centre] = 1
            let response = SignalProcessing.butterworthLowPassFiltFilt(impulse, cutoffHz: ratio * 240, sampleRateHz: 240, order: order)
            for offset in 1...300 {
                XCTAssertEqual(response[centre + offset], response[centre - offset], accuracy: 1e-13, "order \(order), offset \(offset)")
            }
            XCTAssertEqual(response.reduce(0, +), 1, accuracy: 1e-9, "unit gain at DC, order \(order)")
            var atCutoff = 0.0
            for index in response.indices { atCutoff += response[index] * cos(2 * Double.pi * ratio * Double(index - centre)) }
            XCTAssertEqual(atCutoff, 0.5, accuracy: 1e-9, "|H|² at the cutoff, order \(order)")
            XCTAssertEqual(response.max(), response[centre], "the peak stays on the impulse")
        }
    }

    /// The whole operation (padding and start-up included) is linear with unit gain at DC:
    /// `filtfilt(α·x + c) = α·filtfilt(x) + c`. A symmetric impulse response with unit sum also reproduces a
    /// straight line; the start-up state assumes a constant, so that holds away from the two ends.
    func testOperationIsAffineAndKeepsStraightLinesAwayFromTheEnds() {
        let filtered = SignalProcessing.butterworthLowPassFiltFilt(signal40, cutoffHz: 7, sampleRateHz: 120, order: 4)
        let transformed = SignalProcessing.butterworthLowPassFiltFilt(signal40.map { -3.5 * $0 + 120 }, cutoffHz: 7, sampleRateHz: 120, order: 4)
        MathTestSupport.assertEqual(transformed, filtered.map { -3.5 * $0 + 120 }, accuracy: 1e-10)
        let line = (0..<400).map { 2.5 - 0.75 * Double($0) }
        for order in [1, 2, 4] {
            let result = SignalProcessing.butterworthLowPassFiltFilt(line, cutoffHz: 12, sampleRateHz: 120, order: order)
            MathTestSupport.assertEqual(Array(result[150..<250]), Array(line[150..<250]), accuracy: 1e-9, "order \(order)")
        }
    }

    // MARK: - Extreme parameters

    /// A cutoff far too low for double-precision sections used to return NaN for every sample. Below
    /// `butterworthMinimumCutoffRatio` the input now comes back unchanged, as for every other unusable argument.
    func testCutoffTooLowForDoublePrecisionReturnsTheInputNotNaN() {
        XCTAssertEqual(SignalProcessing.butterworthMinimumCutoffRatio, 1e-6)
        for cutoff in [1e-8, 1e-10, 1e-300, Double.leastNonzeroMagnitude] {
            for order in [1, 2, 4, 8] {
                XCTAssertEqual(SignalProcessing.butterworthLowPassFiltFilt(signal40, cutoffHz: cutoff, sampleRateHz: 240, order: order), signal40,
                               "cutoff \(cutoff), order \(order)")
            }
        }
        // Just above the limit the result is finite and still inside the range the padded data span.
        for order in [1, 2, 4] {
            let low = SignalProcessing.butterworthLowPassFiltFilt(signal40, cutoffHz: 240 * 2e-6, sampleRateHz: 240, order: order)
            XCTAssertTrue(low.allSatisfy(\.isFinite), "order \(order)")
            XCTAssertTrue(low.allSatisfy { abs($0) < 10 }, "order \(order)")
        }
    }

    func testEveryOrderStaysFiniteAcrossTheUsableCutoffRange() {
        for order in SignalProcessing.butterworthSupportedOrders {
            for ratio in [1e-6, 1e-4, 1e-2, 0.1, 0.4, 0.499, 0.4999999] {
                let result = SignalProcessing.butterworthLowPassFiltFilt(signal40, cutoffHz: ratio * 240, sampleRateHz: 240, order: order)
                XCTAssertEqual(result.count, signal40.count)
                XCTAssertTrue(result.allSatisfy(\.isFinite), "order \(order), ratio \(ratio)")
            }
        }
    }

    func testSamplesTooLargeForTheArithmeticComeBackUnchanged() {
        var huge = signal40
        huge[0] = 1.5e308
        huge[12] = -1.5e308
        XCTAssertEqual(SignalProcessing.butterworthLowPassFiltFilt(huge, cutoffHz: 6, sampleRateHz: 240), huge)
        let large = signal40.map { $0 * 1e150 }
        XCTAssertTrue(SignalProcessing.butterworthLowPassFiltFilt(large, cutoffHz: 6, sampleRateHz: 240).allSatisfy(\.isFinite))
    }
}
