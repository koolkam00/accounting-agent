import XCTest
@testable import Core

/// Reference values: a Python transcription of Algorithm 1 of Casiez, Roussel & Vogel (CHI 2012), written
/// separately from the Swift code. It uses the same update equations as the authors' published Python reference
/// (derivative from the previous FILTERED value, `alpha = 1 / (1 + tau/te)`, `tau = 1 / (2*pi*cutoff)`); that
/// reference was read to confirm the equations but not executed:
///
///     dx    = 0.0 if xhat is None else (x - xhat) * freq          # freq = 1 / (t - t_prev)
///     dxhat = dx if dxhat is None else ad*dx + (1-ad)*dxhat       # ad = alpha(dcutoff)
///     a     = alpha(mincutoff + beta*abs(dxhat))
///     xhat  = x if xhat is None else a*x + (1-a)*xhat
///
/// run on `input` with timestamps `1.0 + k/fps` (and once with the irregular timestamps below).
final class OneEuroFilterTests: XCTestCase {
    private let input = [-0.0424, 0.1543, 0.1941, 0.0783, -0.0486, -0.2778, -0.3747, -0.3892, -0.3909, -0.2176, -0.081, 0.0002,
                         -0.0354, -0.1563, -0.4384, -0.6564, -0.7122, -0.6655, -0.5216, -0.3118, -0.3031, -0.4162, -0.4646, -0.7645]

    private func run(_ filter: OneEuroFilter, fps: Double) -> [Double] {
        var filter = filter
        return input.enumerated().map { filter.filter($1, timestamp: 1.0 + Double($0) / fps) }
    }

    private func assertEqual(_ actual: [Double], _ expected: [Double], accuracy: Double, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.count, expected.count, file: file, line: line)
        for (index, pair) in zip(actual, expected).enumerated() {
            XCTAssertEqual(pair.0, pair.1, accuracy: accuracy, "index \(index)", file: file, line: line)
        }
    }

    func testMatchesReferenceAt120FpsWithModerateBeta() {
        let expected = [-0.0424, -0.027307361490607453, -0.004260971194084806, 0.004972016932802905, -0.0005050431647726627,
                        -0.018032951925912574, -0.04860341069982811, -0.0917164495492046, -0.13886794378158218, -0.15158775230774466,
                        -0.14109140154600658, -0.12303691070260717, -0.11308404456142784, -0.11809316858713023, -0.16632045373544507,
                        -0.26359605353526494, -0.3692433927882306, -0.4446823405323457, -0.46416724740618354, -0.42889987284218084,
                        -0.4022229092727438, -0.40511173102119014, -0.4173672459877271, -0.49817665762496016]
        assertEqual(run(OneEuroFilter(minCutoff: 1, beta: 0.5, derivativeCutoff: 1), fps: 120), expected, accuracy: 1e-11)
    }

    func testMatchesReferenceAt60FpsWithLargeBeta() {
        let expected = [-0.0424, 0.15162503565055796, 0.1933446456283312, 0.08665416168451495, -0.04625702281362321,
                        -0.27582011637509973, -0.373716459083309, -0.38894628981466434, -0.3908434873253154, -0.22129432842062505,
                        -0.08280793552606197, -0.0009323735382871122, -0.03416451743857473, -0.15245783054566692, -0.4360710469613541,
                        -0.6549136273659841, -0.7116400642500633, -0.6666710307061934, -0.5258746485938504, -0.3139934241065794,
                        -0.30328863757693886, -0.40691748362361324, -0.4625698855902184, -0.7621188919298604]
        assertEqual(run(OneEuroFilter(minCutoff: 4, beta: 128, derivativeCutoff: 8), fps: 60), expected, accuracy: 1e-11)
    }

    func testMatchesReferenceAt240FpsWithZeroBeta() {
        let expected = [-0.0424, 0.03541200848696035, 0.0981869517629712, 0.09031992756693619, 0.0353649779845958,
                        -0.08851908874014298, -0.20172860320764702, -0.2758898940986937, -0.32138642351648194, -0.28032983954344814,
                        -0.2014775001115253, -0.12169645613436743, -0.08755867994157639, -0.1147518684509354, -0.24278293687434505,
                        -0.40640456588443696, -0.5273733351507, -0.5820144801305132, -0.5581152831775351, -0.46067610216544363,
                        -0.39834100811847045, -0.40540579727888804, -0.4288222680695033, -0.5616120928069728]
        assertEqual(run(OneEuroFilter(minCutoff: 25, beta: 0, derivativeCutoff: 4), fps: 240), expected, accuracy: 1e-11)
    }

    func testMatchesReferenceWithIrregularTimestamps() {
        let times = [2.0172, 2.0232, 2.0304, 2.0371, 2.0554, 2.0712, 2.0876, 2.0928, 2.0989, 2.1055, 2.1145, 2.1206, 2.1271, 2.1318,
                     2.1414, 2.1471999999999998, 2.1537, 2.1699, 2.1776, 2.189, 2.2041, 2.2192, 2.2368, 2.2545]
        let expected = [-0.0424, -0.00011470648201485772, 0.068485132564095, 0.07173044699559938, 0.016409757854436338,
                        -0.07499006938151359, -0.2377870638688188, -0.28797434137660455, -0.3288827570883399, -0.28921417180500986,
                        -0.22991049461414692, -0.20349142832805966, -0.16295056272355496, -0.1617162173824137, -0.2147478981717283,
                        -0.37528925062899154, -0.5415586941580418, -0.6295040844784304, -0.5768891360608721, -0.4589625762079191,
                        -0.401324367141957, -0.40673874682820205, -0.4317010426621474, -0.6356395878902659]
        var filter = OneEuroFilter(minCutoff: 2, beta: 3, derivativeCutoff: 1.5)
        assertEqual(zip(input, times).map { filter.filter($0, timestamp: $1) }, expected, accuracy: 1e-10)
        let parameters = OneEuroFilter.Parameters(minCutoff: 2, beta: 3, derivativeCutoff: 1.5)
        assertEqual(OneEuroFilter.smooth(input, timestamps: times, parameters: parameters, mode: .causal), expected, accuracy: 1e-10)
    }

    // MARK: - Behaviour

    func testFirstSampleIsReturnedUnchangedAndConstantInputStaysConstant() {
        var filter = OneEuroFilter(minCutoff: 1, beta: 0.1, derivativeCutoff: 1)
        XCTAssertNil(filter.lastValue)
        XCTAssertEqual(filter.filter(3.25, timestamp: 0), 3.25)
        for frame in 1...50 {
            XCTAssertEqual(filter.filter(3.25, timestamp: Double(frame) / 60), 3.25, accuracy: 1e-15)
        }
        XCTAssertEqual(filter.lastValue ?? .nan, 3.25, accuracy: 1e-15)
    }

    /// With beta = 0 the filter is a plain exponential smoother with alpha = 1 / (1 + fps / (2π·minCutoff)).
    func testZeroBetaIsAFixedExponentialSmoother() {
        let fps = 120.0
        let alpha = 1 / (1 + fps / (2 * Double.pi * 3))
        XCTAssertEqual(OneEuroFilter.alpha(cutoff: 3, interval: 1 / fps), alpha, accuracy: 1e-15)
        var expected = [input[0]]
        for value in input.dropFirst() { expected.append(alpha * value + (1 - alpha) * (expected.last ?? 0)) }
        var filter = OneEuroFilter(minCutoff: 3, beta: 0, derivativeCutoff: 1)
        // Timestamps k/fps are not exactly evenly spaced in binary, hence 1e-9 rather than 1e-15.
        assertEqual(input.enumerated().map { filter.filter($1, timestamp: Double($0) / fps) }, expected, accuracy: 1e-9)
    }

    func testAlphaGrowsWithCutoffAndInterval() {
        XCTAssertLessThan(OneEuroFilter.alpha(cutoff: 1, interval: 1.0 / 60), OneEuroFilter.alpha(cutoff: 10, interval: 1.0 / 60))
        XCTAssertLessThan(OneEuroFilter.alpha(cutoff: 5, interval: 1.0 / 240), OneEuroFilter.alpha(cutoff: 5, interval: 1.0 / 30))
        XCTAssertEqual(OneEuroFilter.alpha(cutoff: 1e9, interval: 1), 1, accuracy: 1e-9)
    }

    func testDuplicateOrOutOfOrderTimestampReturnsLastOutputAndKeepsState() {
        var filter = OneEuroFilter(minCutoff: 1, beta: 0.5, derivativeCutoff: 1)
        _ = filter.filter(1, timestamp: 0.0)
        let second = filter.filter(2, timestamp: 0.01)
        let snapshot = filter
        XCTAssertEqual(filter.filter(100, timestamp: 0.01), second, "duplicate timestamp")
        XCTAssertEqual(filter.filter(-100, timestamp: 0.005), second, "timestamp going backwards")
        XCTAssertEqual(filter, snapshot, "ignored samples leave the state untouched")
    }

    func testNonFiniteSamplesPassThroughWithoutPoisoningTheState() {
        var filter = OneEuroFilter(minCutoff: 1, beta: 0.5, derivativeCutoff: 1)
        _ = filter.filter(1, timestamp: 0.0)
        let snapshot = filter
        XCTAssertTrue(filter.filter(.nan, timestamp: 0.01).isNaN)
        XCTAssertEqual(filter.filter(.infinity, timestamp: 0.02), .infinity)
        XCTAssertTrue(filter.filter(2, timestamp: .nan) == 2)
        XCTAssertEqual(filter, snapshot)
        XCTAssertTrue(filter.filter(1.5, timestamp: 0.03).isFinite)
    }

    func testResetForgetsHistory() {
        var filter = OneEuroFilter(minCutoff: 1, beta: 0, derivativeCutoff: 1)
        _ = filter.filter(0, timestamp: 0)
        XCTAssertLessThan(filter.filter(10, timestamp: 0.01), 1)
        filter.reset()
        XCTAssertNil(filter.lastValue)
        XCTAssertEqual(filter.filter(10, timestamp: 5), 10)
    }

    func testParametersAreClampedNotTrapped() {
        let clamped = OneEuroFilter.Parameters(minCutoff: -5, beta: -1, derivativeCutoff: 0)
        XCTAssertEqual(clamped.minCutoff, 1e-6)
        XCTAssertEqual(clamped.beta, 0)
        XCTAssertEqual(clamped.derivativeCutoff, 1e-6)
        let fallback = OneEuroFilter.Parameters(minCutoff: .nan, beta: .infinity, derivativeCutoff: .nan)
        XCTAssertEqual(fallback, OneEuroFilter.Parameters(minCutoff: 1, beta: 0, derivativeCutoff: 1))
        var filter = OneEuroFilter(minCutoff: -1, beta: .nan, derivativeCutoff: -1)
        XCTAssertEqual(filter.parameters.beta, 0)
        _ = filter.filter(0, timestamp: 0)
        XCTAssertTrue(filter.filter(1, timestamp: 0.01).isFinite)
    }

    /// The defining property: a steady motion lags by at most speed / (2π·(minCutoff + beta·speed)), which is
    /// below 1/(2π·beta) at every speed. (The speed estimate is taken against the previous FILTERED value, so it
    /// includes the lag itself and the real lag is smaller still.)
    func testSteadyMotionLagIsBoundedByOneOverTwoPiBeta() throws {
        let parameters = OneEuroFilter.Parameters(minCutoff: 1, beta: 2, derivativeCutoff: 4)
        let bound = try XCTUnwrap(parameters.maximumSteadyLag)
        XCTAssertEqual(bound, 1 / (4 * Double.pi), accuracy: 1e-15)
        XCTAssertNil(OneEuroFilter.Parameters(minCutoff: 1, beta: 0, derivativeCutoff: 1).maximumSteadyLag)
        let fps = 240.0
        var previousLag = 0.0
        for speed in [0.2, 1, 5, 25] {
            var filter = OneEuroFilter(parameters: parameters)
            var lag = 0.0
            for frame in 0..<2400 {
                let time = Double(frame) / fps
                lag = speed * time - filter.filter(speed * time, timestamp: time)
            }
            XCTAssertGreaterThan(lag, 0, "a causal low-pass always trails a ramp")
            XCTAssertLessThan(lag, bound, "speed \(speed)")
            XCTAssertLessThanOrEqual(lag, speed / (2 * Double.pi * (1 + 2 * speed)) + 1e-12, "speed \(speed)")
            XCTAssertGreaterThan(lag, previousLag, "lag grows with speed but saturates below the bound")
            previousLag = lag
        }
        // With beta = 0 nothing bounds the lag: it is exactly speed / (2π·minCutoff).
        var fixed = OneEuroFilter(minCutoff: 1, beta: 0, derivativeCutoff: 4)
        var lag = 0.0
        for frame in 0..<2400 {
            let time = Double(frame) / fps
            lag = 25 * time - fixed.filter(25 * time, timestamp: time)
        }
        XCTAssertEqual(lag, 25 / (2 * Double.pi), accuracy: 1e-6)
        XCTAssertGreaterThan(lag, 40 * bound)
    }

    func testReducesJitterOfAStationaryJoint() throws {
        var generator = SeededGenerator(seed: 240)
        let fps = 240.0
        let noisy = (0..<4800).map { _ in generator.nextGaussian(mean: 0, standardDeviation: 0.01) }
        let times = (0..<4800).map { Double($0) / fps }
        let causal = OneEuroFilter.smooth(noisy, timestamps: times, parameters: .recommended(fps: fps), mode: .causal)
        let ratio = try XCTUnwrap(Stats.standardDeviation(Array(causal.dropFirst(240)))) / 0.01
        XCTAssertLessThan(ratio, 0.75, "recommended 240 fps settings cut resting jitter by at least a quarter")
        XCTAssertGreaterThan(ratio, 0.2)
    }

    func testScalingParametersMakesTheFilterUnitIndependent() {
        let fps = 120.0
        let normalised = OneEuroFilter.Parameters(minCutoff: 2, beta: 8, derivativeCutoff: 3)
        let pixelsPerLegLength = 412.0
        let times = input.indices.map { Double($0) / fps }
        let inLegLengths = OneEuroFilter.smooth(input, timestamps: times, parameters: normalised, mode: .causal)
        let inPixels = OneEuroFilter.smooth(input.map { $0 * pixelsPerLegLength }, timestamps: times,
                                            parameters: normalised.scaled(forSignalUnitsPerLegLength: pixelsPerLegLength), mode: .causal)
        assertEqual(inPixels.map { $0 / pixelsPerLegLength }, inLegLengths, accuracy: 1e-12)
        XCTAssertEqual(normalised.scaled(forSignalUnitsPerLegLength: 0), normalised)
        XCTAssertEqual(normalised.scaled(forSignalUnitsPerLegLength: .nan), normalised)
        XCTAssertEqual(normalised.scaled(forSignalUnitsPerLegLength: 4).beta, 2)
    }

    // MARK: - Whole-series smoothing

    func testSmoothKeepsCountAndRejectsMismatchedTimestamps() {
        let times = input.indices.map { Double($0) / 60 }
        for mode in OneEuroFilter.Mode.allCases {
            XCTAssertEqual(OneEuroFilter.smooth(input, timestamps: times, parameters: .recommended(fps: 60, mode: mode), mode: mode).count, input.count)
        }
        XCTAssertEqual(OneEuroFilter.smooth(input, timestamps: [0, 1], parameters: .recommended(fps: 60)), input)
        XCTAssertEqual(OneEuroFilter.smooth([], timestamps: [], parameters: .recommended(fps: 60)), [])
    }

    /// Phase of the component at `frequency`, in degrees, by projection onto sine and cosine over whole cycles.
    private func phaseDegrees(_ signal: [Double], frequency: Double, fps: Double, range: Range<Int>) -> Double {
        var sine = 0.0
        var cosine = 0.0
        for index in range {
            let angle = 2 * Double.pi * frequency * Double(index) / fps
            sine += signal[index] * sin(angle)
            cosine += signal[index] * cos(angle)
        }
        return Angles.degrees(fromRadians: atan2(cosine, sine))
    }

    func testZeroPhaseModeRemovesTheLagOfACausalPass() {
        let fps = 120.0
        let frequency = 3.0        // step frequency
        let count = 480            // 4 s = 12 whole cycles
        let times = (0..<count).map { Double($0) / fps }
        let signal = times.map { 0.05 * sin(2 * Double.pi * frequency * $0) }
        let parameters = OneEuroFilter.Parameters(minCutoff: 6, beta: 0, derivativeCutoff: 1)
        let causal = OneEuroFilter.smooth(signal, timestamps: times, parameters: parameters, mode: .causal)
        let zeroPhase = OneEuroFilter.smooth(signal, timestamps: times, parameters: parameters, mode: .zeroPhase)
        let middle = 120..<360      // 6 whole cycles, away from the ends
        // A first-order low-pass at 6 Hz delays a 3 Hz sine by ≈ atan(3/6) = 26.6°.
        XCTAssertEqual(phaseDegrees(causal, frequency: frequency, fps: fps, range: middle), -26.6, accuracy: 3)
        XCTAssertEqual(phaseDegrees(zeroPhase, frequency: frequency, fps: fps, range: middle), 0, accuracy: 0.5)
    }
}
