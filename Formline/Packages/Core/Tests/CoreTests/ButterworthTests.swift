import XCTest
@testable import Core

/// Reference values: SciPy 1.18.1 on `MathTestSupport.filterInput` (called `sig` below).
///
///     b, a = signal.butter(2, 8/(120/2));  signal.filtfilt(b, a, sig)                       # order 2, 8 Hz @ 120 fps
///     signal.sosfiltfilt(signal.butter(4, 7/(240/2), output='sos'), sig)                    # order 4, 7 Hz @ 240 fps
///     signal.sosfiltfilt(signal.butter(3, 12/(60/2), output='sos'), sig)                    # order 3, 12 Hz @ 60 fps
///     signal.sosfiltfilt(signal.butter(1, 5/(60/2),  output='sos'), sig)                    # order 1, 5 Hz @ 60 fps
///     signal.filtfilt(b, a, sig[:10])                                                       # shortest input order 2 accepts
/// (defaults: padtype='odd', padlen = 3·(order+1), steady-state initial conditions).
final class ButterworthTests: XCTestCase {
    private let input = MathTestSupport.filterInput

    func testOrder2DesignMatchesScipyButter() throws {
        let sections = SignalProcessing.butterworthLowPassSections(order: 2, cutoffHz: 8, sampleRateHz: 120)
        let biquad = try XCTUnwrap(sections.first)
        XCTAssertEqual(sections.count, 1)
        XCTAssertEqual(biquad.b0, 0.033571809367640704, accuracy: 1e-15)
        XCTAssertEqual(biquad.b1, 0.06714361873528141, accuracy: 1e-15)
        XCTAssertEqual(biquad.b2, 0.033571809367640704, accuracy: 1e-15)
        XCTAssertEqual(biquad.a1, -1.4189826522181201, accuracy: 1e-14)
        XCTAssertEqual(biquad.a2, 0.553269889688683, accuracy: 1e-14)
        XCTAssertEqual(biquad.gainAtDC, 1, accuracy: 1e-13)
    }

    func testSectionCountsAndUnitGainAtDC() {
        for order in SignalProcessing.butterworthSupportedOrders {
            let sections = SignalProcessing.butterworthLowPassSections(order: order, cutoffHz: 6, sampleRateHz: 240)
            XCTAssertEqual(sections.count, (order + 1) / 2, "order \(order)")
            for section in sections { XCTAssertEqual(section.gainAtDC, 1, accuracy: 1e-10, "order \(order)") }
        }
    }

    func testOrder2FiltFiltMatchesScipy() {
        let expected = [0.3535777593667817, 0.446589959138782, 0.5496204648207736, 0.6667607766212046, 0.7928270566354942, 0.9132273622745092,
                        1.0092926875411203, 1.0661911946452034, 1.0787160433712892, 1.0511307315709788, 0.9915365008727647, 0.9052795766884996,
                        0.7921630659026163, 0.6496191011555934, 0.4794589916391131, 0.29233409223725726, 0.10579353188868271, -0.06271504919966933,
                        -0.20265681438198474, -0.31257484534167224, -0.39643840941426817, -0.4564046471427696, -0.4875358121393377,
                        -0.47921758637197504, -0.42215370093494176, -0.31540770726118716, -0.1683178796397351, 0.004167277061539583,
                        0.18936069102339542, 0.3821544400911828, 0.5837758345411076, 0.7949524997701277, 1.0090763490775754, 1.2109355660982508,
                        1.3823573996281693, 1.5106717755427403, 1.5935691933557112, 1.6373318018056955, 1.6501856963654955, 1.6353692558891884,
                        1.5893028702378154, 1.506380200575235, 1.3861141505491803, 1.2371109631783772, 1.0750922102071017, 0.9160767763966665,
                        0.7690696017773282, 0.6328718010488036]
        MathTestSupport.assertEqual(SignalProcessing.butterworthLowPassFiltFilt(input, cutoffHz: 8, sampleRateHz: 120), expected, accuracy: 1e-10)
        MathTestSupport.assertEqual(SignalProcessing.butterworthLowPassFiltFilt(input, cutoffHz: 8, sampleRateHz: 120, order: 2), expected, accuracy: 1e-10)
    }

    func testOrder4FiltFiltMatchesScipy() {
        let expected = [0.39998207306182915, 0.4439334244705602, 0.4826409016867455, 0.5146960838459849, 0.5389049817117205, 0.5543424259790595,
                        0.5603984079903177, 0.5568137800890992, 0.543702939779467, 0.5215616835675352, 0.49125924171771523, 0.45401440475922056,
                        0.411356444173799, 0.36507214595750465, 0.31714078516606586, 0.26965939587873355, 0.22476128795353129, 0.18453134031727897,
                        0.15092197576308175, 0.12567374685447652, 0.11024413118494034, 0.10574758303133122, 0.11290930142335082, 0.13203466172864456,
                        0.16299578243132834, 0.20523611833636132, 0.257793171248564, 0.319338418324391, 0.3882325524176928, 0.4625933225894541,
                        0.5403727745641739, 0.6194404747744621, 0.6976692009231836, 0.7730194641964526, 0.8436191004978177, 0.9078341790286344,
                        0.9643278005783568, 1.0121040523490492, 1.0505353362476664, 1.0793722786306141, 1.0987362830521588, 1.109095464011249,
                        1.1112252992049572, 1.1061559948726254, 1.0951093104945466, 1.0794283253152386, 1.0605041568597644, 1.0397038055603283]
        // 7 Hz at 240 fps puts the poles close to z = 1; scipy's own transfer-function and SOS forms differ by 1.5e-12 here.
        MathTestSupport.assertEqual(SignalProcessing.butterworthLowPassFiltFilt(input, cutoffHz: 7, sampleRateHz: 240, order: 4), expected, accuracy: 1e-9)
    }

    func testOddOrdersMatchScipy() {
        let order3 = [0.35178256662241225, 0.23955711694007945, 0.19231796584937005, 0.30798298643907873, 0.6336896031065349, 1.067762968364189,
                      1.3949284959239143, 1.44150419424279, 1.21411808923224, 0.8999203313448296, 0.7260197370134238, 0.78589679674517,
                      0.9613059082769011, 1.0114835261446862, 0.773106048501571, 0.2991569924511669, -0.18424508661056918, -0.44848043098117096,
                      -0.41707301081994475, -0.21434964422572017, -0.08245673116667514, -0.1978293898861627, -0.5201333224912026, -0.8168190745020084,
                      -0.845604923836514, -0.5389554780681415, -0.053840077503439845, 0.3421320392999226, 0.4676514332733718, 0.36592159552046377,
                      0.2722124522492527, 0.425662586837143, 0.8732349276972912, 1.4268818670420167, 1.809049455157687, 1.8611840309065335,
                      1.648706485114591, 1.4021559006462523, 1.3460197945896795, 1.528580152995471, 1.7875122189664747, 1.8850722089331895,
                      1.689198384072717, 1.2581971999443946, 0.7912671677293208, 0.49778002703588065, 0.4713413071859158, 0.6384286053891424]
        MathTestSupport.assertEqual(SignalProcessing.butterworthLowPassFiltFilt(input, cutoffHz: 12, sampleRateHz: 60, order: 3), order3, accuracy: 1e-10)
        let order1 = [0.34781761210028217, 0.375125408307032, 0.42320187812183163, 0.532517137146975, 0.7045378266289557, 0.8948790284278499,
                      1.0405903713042446, 1.0900827352068292, 1.0443747810721447, 0.9532621511866355, 0.8707082206637281, 0.8223843277394393,
                      0.7850702641334606, 0.6989699204673783, 0.5274887780569244, 0.2916410045725122, 0.05801813564581053, -0.11236527703003055,
                      -0.19968696235267364, -0.2251011933807381, -0.2471046467708255, -0.3134544472032222, -0.40761304537875487, -0.46688297337708085,
                      -0.4327781233811449, -0.2888910027018625, -0.07772956913463093, 0.13079280655805975, 0.2870319096468005, 0.3953623938516471,
                      0.5125919936843456, 0.6925424496402274, 0.9420903417234908, 1.209379397277703, 1.4141940009299108, 1.5148546109995422,
                      1.5267494787953826, 1.4999149055467076, 1.4950292154593308, 1.5302122690798359, 1.559690668900659, 1.5248958429996389,
                      1.3962429142835393, 1.191281752683571, 0.96932882623021, 0.7924568205003099, 0.6899360037856181, 0.6436599723818219]
        MathTestSupport.assertEqual(SignalProcessing.butterworthLowPassFiltFilt(input, cutoffHz: 5, sampleRateHz: 60, order: 1), order1, accuracy: 1e-10)
    }

    /// "Inputs too short for the padding are returned unchanged": order 2 pads 9 samples, so 10 is the shortest input filtered.
    func testShortestAcceptedInputMatchesScipyAndShorterInputIsReturnedUnchanged() {
        XCTAssertEqual(SignalProcessing.butterworthPadLength(order: 2), 9)
        XCTAssertEqual(SignalProcessing.butterworthPadLength(order: 4), 15)
        let ten = Array(input.prefix(10))
        let expected = [0.35929845705868957, 0.4479266515994926, 0.5427089116166757, 0.6466185878542018, 0.7536601624345917,
                        0.8491809442319889, 0.9158231839553712, 0.9422278499280546, 0.929724866343377, 0.8930658297050457]
        MathTestSupport.assertEqual(SignalProcessing.butterworthLowPassFiltFilt(ten, cutoffHz: 8, sampleRateHz: 120), expected, accuracy: 1e-10)
        let nine = Array(input.prefix(9))
        XCTAssertEqual(SignalProcessing.butterworthLowPassFiltFilt(nine, cutoffHz: 8, sampleRateHz: 120), nine)
        let fifteen = Array(input.prefix(15))
        XCTAssertEqual(SignalProcessing.butterworthLowPassFiltFilt(fifteen, cutoffHz: 8, sampleRateHz: 120, order: 4), fifteen)
        XCTAssertNotEqual(SignalProcessing.butterworthLowPassFiltFilt(Array(input.prefix(16)), cutoffHz: 8, sampleRateHz: 120, order: 4), Array(input.prefix(16)))
        XCTAssertEqual(SignalProcessing.butterworthLowPassFiltFilt([], cutoffHz: 8, sampleRateHz: 120), [])
        XCTAssertEqual(SignalProcessing.butterworthLowPassFiltFilt([1.5], cutoffHz: 8, sampleRateHz: 120), [1.5])
    }

    /// "Cutoff ≥ Nyquist must not crash (return the input)", and the same for every other unusable argument.
    func testUnusableArgumentsReturnTheInputUnchanged() {
        XCTAssertEqual(SignalProcessing.butterworthLowPassFiltFilt(input, cutoffHz: 60, sampleRateHz: 120), input, "cutoff at Nyquist")
        XCTAssertEqual(SignalProcessing.butterworthLowPassFiltFilt(input, cutoffHz: 500, sampleRateHz: 120), input, "cutoff above Nyquist")
        XCTAssertEqual(SignalProcessing.butterworthLowPassFiltFilt(input, cutoffHz: 0, sampleRateHz: 120), input)
        XCTAssertEqual(SignalProcessing.butterworthLowPassFiltFilt(input, cutoffHz: -3, sampleRateHz: 120), input)
        XCTAssertEqual(SignalProcessing.butterworthLowPassFiltFilt(input, cutoffHz: 8, sampleRateHz: 0), input)
        XCTAssertEqual(SignalProcessing.butterworthLowPassFiltFilt(input, cutoffHz: .nan, sampleRateHz: 120), input)
        XCTAssertEqual(SignalProcessing.butterworthLowPassFiltFilt(input, cutoffHz: 8, sampleRateHz: .infinity), input)
        XCTAssertEqual(SignalProcessing.butterworthLowPassFiltFilt(input, cutoffHz: 8, sampleRateHz: 120, order: 0), input)
        XCTAssertEqual(SignalProcessing.butterworthLowPassFiltFilt(input, cutoffHz: 8, sampleRateHz: 120, order: 9), input)
        var withNaN = input
        withNaN[20] = .nan
        let result = SignalProcessing.butterworthLowPassFiltFilt(withNaN, cutoffHz: 8, sampleRateHz: 120)
        XCTAssertEqual(result.count, withNaN.count)
        XCTAssertEqual(result.filter(\.isNaN).count, 1, "one bad sample is not smeared over the series")
        // Just below Nyquist is still a valid (if pointless) filter and must stay finite.
        XCTAssertTrue(SignalProcessing.butterworthLowPassFiltFilt(input, cutoffHz: 59.9, sampleRateHz: 120).allSatisfy(\.isFinite))
    }

    /// Invariant: filtfilt has zero phase lag on a sinusoid and its gain AT the cutoff is −6 dB (two passes of −3 dB).
    func testZeroPhaseAndMinusSixDecibelsAtTheCutoff() {
        for (order, sampleRate, cutoff) in [(2, 240.0, 8.0), (4, 240.0, 8.0), (2, 120.0, 6.0), (4, 120.0, 12.0), (2, 60.0, 6.0)] {
            let count = Int(sampleRate) * 4                    // 4 s: a whole number of cycles for every case
            let signal = (0..<count).map { sin(2 * Double.pi * cutoff * Double($0) / sampleRate + 0.7) }
            let filtered = SignalProcessing.butterworthLowPassFiltFilt(signal, cutoffHz: cutoff, sampleRateHz: sampleRate, order: order)
            let middle = Int(sampleRate)..<(3 * Int(sampleRate))
            let before = MathTestSupport.sinusoidFit(signal, frequency: cutoff, sampleRate: sampleRate, range: middle)
            let after = MathTestSupport.sinusoidFit(filtered, frequency: cutoff, sampleRate: sampleRate, range: middle)
            XCTAssertEqual(after.amplitude / before.amplitude, 0.5, accuracy: 1e-6, "order \(order) at \(sampleRate) fps")
            XCTAssertEqual(20 * log10(after.amplitude / before.amplitude), -6.0206, accuracy: 1e-3)
            XCTAssertEqual(after.phaseDegrees - before.phaseDegrees, 0, accuracy: 1e-6, "zero phase, order \(order) at \(sampleRate) fps")
        }
    }

    /// The squared-magnitude response of the forward–backward filter is 1 / (1 + (Ω/Ωc)^(2·order)) on the warped axis.
    func testMagnitudeResponseFollowsTheButterworthFormula() {
        let sampleRate = 240.0
        let cutoff = 8.0
        let count = 960
        let middle = 240..<720
        for order in [2, 4] {
            for frequency in [1.0, 4, 8, 12, 20, 40] {
                let signal = (0..<count).map { cos(2 * Double.pi * frequency * Double($0) / sampleRate) }
                let filtered = SignalProcessing.butterworthLowPassFiltFilt(signal, cutoffHz: cutoff, sampleRateHz: sampleRate, order: order)
                let gain = MathTestSupport.sinusoidFit(filtered, frequency: frequency, sampleRate: sampleRate, range: middle).amplitude
                let warpedRatio = tan(Double.pi * frequency / sampleRate) / tan(Double.pi * cutoff / sampleRate)
                let expected = 1 / (1 + pow(warpedRatio, Double(2 * order)))
                XCTAssertEqual(gain, expected, accuracy: 1e-6, "order \(order), \(frequency) Hz")
            }
        }
    }

    func testConstantAndLengthArePreserved() {
        let constant = [Double](repeating: 4.2, count: 64)
        for order in 1...8 {
            let filtered = SignalProcessing.butterworthLowPassFiltFilt(constant, cutoffHz: 6, sampleRateHz: 120, order: order)
            MathTestSupport.assertEqual(filtered, constant, accuracy: 1e-9, "order \(order)")
        }
        XCTAssertEqual(SignalProcessing.butterworthLowPassFiltFilt(input, cutoffHz: 8, sampleRateHz: 120).count, input.count)
    }

    func testRemovesHighFrequencyNoiseFromASlowSignal() throws {
        var generator = SeededGenerator(seed: 66)
        let sampleRate = 120.0
        let times = (0..<480).map { Double($0) / sampleRate }
        let clean = times.map { 20 * sin(2 * Double.pi * 1.4 * $0) + 5 * sin(2 * Double.pi * 2.8 * $0 + 1) }      // a knee-angle-like curve, degrees
        let noisy = clean.map { $0 + generator.nextGaussian(mean: 0, standardDeviation: 2) }
        let filtered = SignalProcessing.butterworthLowPassFiltFilt(noisy, cutoffHz: 7, sampleRateHz: sampleRate, order: 4)
        func rmsError(_ signal: [Double]) -> Double {
            (zip(signal, clean).reduce(0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) } / Double(clean.count)).squareRoot()
        }
        XCTAssertEqual(rmsError(noisy), 2, accuracy: 0.25)
        XCTAssertLessThan(rmsError(filtered), 0.9, "noise cut by more than half, signal kept")
        // The peak is not delayed: filtering the clean curve leaves its largest value on the same sample.
        let smoothedClean = SignalProcessing.butterworthLowPassFiltFilt(clean, cutoffHz: 7, sampleRateHz: sampleRate, order: 4)
        let interior = 60..<420
        let truePeak = try XCTUnwrap(interior.max { clean[$0] < clean[$1] })
        let filteredPeak = try XCTUnwrap(interior.max { smoothedClean[$0] < smoothedClean[$1] })
        XCTAssertLessThanOrEqual(abs(filteredPeak - truePeak), 1)
        XCTAssertEqual(smoothedClean[truePeak], clean[truePeak], accuracy: 0.05)
    }
}
