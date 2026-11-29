import XCTest
@testable import Core

/// Review tests: the 1-€ filter checked against the paper itself (Casiez, Roussel & Vogel, CHI 2012) rather than
/// against numbers produced by another program. `PaperOneEuro` below is Algorithm 1 and `PaperLowPass` is
/// Algorithm 2, transcribed line by line with the paper's names (`rate`, `hatxprev`, `firstTime`, `edx`).
final class OneEuroPaperReferenceTests: XCTestCase {
    /// Algorithm 2: `hatx ← alpha·x + (1 − alpha)·hatxprev`, with `hatxprev ← x` on the first call.
    private struct PaperLowPass {
        var firstTime = true
        var hatxprev = 0.0

        mutating func filter(_ x: Double, alpha: Double) -> Double {
            if firstTime {
                firstTime = false
                hatxprev = x
            }
            let hatx = alpha * x + (1 - alpha) * hatxprev
            hatxprev = hatx
            return hatx
        }
    }

    /// Algorithm 1, with `rate` refreshed from the timestamps as the paper's reference code does.
    private struct PaperOneEuro {
        let mincutoff: Double
        let beta: Double
        let dcutoff: Double
        var firstTime = true
        var rate = 0.0
        var lastTime = 0.0
        var xfilt = PaperLowPass()
        var dxfilt = PaperLowPass()

        /// `alpha(rate, cutoff)`: `tau ← 1/(2π·cutoff)`, `te ← 1/rate`, `return 1/(1 + tau/te)`.
        func alpha(_ cutoff: Double) -> Double {
            let tau = 1.0 / (2 * Double.pi * cutoff)
            let te = 1.0 / rate
            return 1.0 / (1.0 + tau / te)
        }

        mutating func filter(_ x: Double, time: Double) -> Double {
            var dx = 0.0
            if firstTime {
                firstTime = false
                rate = 1                                    // unused: both low-pass filters return their input
            } else {
                rate = 1.0 / (time - lastTime)
                dx = (x - xfilt.hatxprev) * rate            // previous FILTERED value
            }
            lastTime = time
            let edx = dxfilt.filter(dx, alpha: alpha(dcutoff))          // the derivative is filtered first …
            let cutoff = mincutoff + beta * abs(edx)                    // … and only then sets the cutoff
            return xfilt.filter(x, alpha: alpha(cutoff))
        }
    }

    private func noisyWalk(count: Int, seed: UInt64) -> [Double] {
        var generator = SeededGenerator(seed: seed)
        var level = 0.0
        return (0..<count).map { index in
            level += 0.03 * generator.nextGaussian() + 0.02 * sin(Double(index) * 0.21)
            return level + 0.01 * generator.nextGaussian()
        }
    }

    func testMatchesAlgorithm1AcrossParametersAndFrameRates() {
        let values = noisyWalk(count: 300, seed: 71)
        var cases = 0
        for fps in [30.0, 60, 120, 240] {
            let times = values.indices.map { 2.5 + Double($0) / fps }
            for minCutoff in [0.5, 1, 4, 25] {
                for beta in [0, 0.007, 1, 64] {
                    for derivativeCutoff in [1.0, 4, 8] {
                        var paper = PaperOneEuro(mincutoff: minCutoff, beta: beta, dcutoff: derivativeCutoff)
                        var filter = OneEuroFilter(minCutoff: minCutoff, beta: beta, derivativeCutoff: derivativeCutoff)
                        for index in values.indices {
                            let expected = paper.filter(values[index], time: times[index])
                            let actual = filter.filter(values[index], timestamp: times[index])
                            XCTAssertEqual(actual, expected, accuracy: 1e-11,
                                           "sample \(index), fps \(fps), minCutoff \(minCutoff), beta \(beta), dcutoff \(derivativeCutoff)")
                        }
                        cases += 1
                    }
                }
            }
        }
        XCTAssertEqual(cases, 192)
    }

    func testMatchesAlgorithm1WithDroppedFramesAndJitteredTimestamps() {
        let values = noisyWalk(count: 200, seed: 72)
        var generator = SeededGenerator(seed: 73)
        var time = 10.0
        var times = [Double]()
        for index in values.indices {
            // Nominal 120 fps with ±20 % timing jitter and a dropped frame every 17th sample.
            time += (1.0 / 120) * (0.8 + 0.4 * generator.nextUniform()) * (index % 17 == 0 ? 2 : 1)
            times.append(time)
        }
        var paper = PaperOneEuro(mincutoff: 1.5, beta: 0.8, dcutoff: 2)
        let expected = zip(values, times).map { paper.filter($0, time: $1) }
        let parameters = OneEuroFilter.Parameters(minCutoff: 1.5, beta: 0.8, derivativeCutoff: 2)
        let actual = OneEuroFilter.smooth(values, timestamps: times, parameters: parameters, mode: .causal)
        for index in values.indices { XCTAssertEqual(actual[index], expected[index], accuracy: 1e-11, "sample \(index)") }
    }

    // MARK: - The equations, by hand

    /// `α = 1/(1 + τ/Δt)`, `τ = 1/(2π·fc)`. With `r = 2π·fc·Δt` this is `r/(r + 1)`, the form most ports use.
    /// By hand for 1 Hz at 120 fps: `τ/Δt = 120/(2π) = 19.0986`, so `α = 1/20.0986 = 0.049755`.
    func testAlphaComesFromCutoffAndSamplingInterval() {
        XCTAssertEqual(OneEuroFilter.alpha(cutoff: 1, interval: 1.0 / 120), 0.049755, accuracy: 5e-7)
        for cutoff in [0.1, 1, 6, 25, 400] {
            for interval in [1.0 / 240, 1.0 / 60, 0.1, 2] {
                let r = 2 * Double.pi * cutoff * interval
                let alpha = OneEuroFilter.alpha(cutoff: cutoff, interval: interval)
                XCTAssertEqual(alpha, r / (r + 1), accuracy: 1e-15)
                XCTAssertGreaterThan(alpha, 0)
                XCTAssertLessThanOrEqual(alpha, 1)
            }
        }
        // Doubling the frame rate and doubling the cutoff cancel: α depends on fc·Δt only.
        XCTAssertEqual(OneEuroFilter.alpha(cutoff: 8, interval: 1.0 / 240), OneEuroFilter.alpha(cutoff: 4, interval: 1.0 / 120), accuracy: 1e-15)
    }

    /// A unit step separates the three variants people get wrong. Δt = 0.01 s, minCutoff 1 Hz, beta 0.1, dcutoff 1 Hz.
    ///
    /// Sample 1 (x = 1 after x̂₀ = 0): `dx = 100`, `α_d = 1/(1 + 1/(2π·0.01)) = 0.0591174`, `d̂x = 5.911740`,
    /// `fc = 1 + 0.1·5.911740 = 1.591174`, `α = 1/(1 + 1/(2π·1.591174·0.01)) = 0.0908896`, so `x̂₁ = 0.0908896`.
    /// Had the RAW derivative set the cutoff: `fc = 11`, `x̂₁ = 0.4086865`.
    ///
    /// Sample 2 (x = 1 again): `dx = (1 − x̂₁)/Δt = 90.91104` (from the previous FILTERED value; the previous raw
    /// value would give 0), `d̂x = 0.0591174·90.91104 + 0.9408826·5.911740 = 10.936677`, `fc = 2.0936677`,
    /// `α = 0.1162557`, `x̂₂ = 0.0908896 + 0.1162557·0.9091104 = 0.1965789`.
    func testDerivativeIsFilteredFirstAndTakenFromThePreviousFilteredValue() {
        var filter = OneEuroFilter(minCutoff: 1, beta: 0.1, derivativeCutoff: 1)
        XCTAssertEqual(filter.filter(0, timestamp: 0), 0)
        let first = filter.filter(1, timestamp: 0.01)
        XCTAssertEqual(first, 0.0908896, accuracy: 1e-7)
        XCTAssertGreaterThan(abs(first - 0.4086865), 0.3, "not the unfiltered-derivative variant")
        let second = filter.filter(1, timestamp: 0.02)
        XCTAssertEqual(second, 0.1965789, accuracy: 1e-7)
        // The previous-raw-value variant: dx = 0, d̂x = 0.9408826·5.911740 = 5.562253, fc = 1.5562253, α = 0.0890711,
        // x̂₂ = 0.0908896 + 0.0890711·0.9091104 = 0.1718651.
        XCTAssertGreaterThan(abs(second - 0.1718651), 0.02, "not the previous-raw-value variant")
    }

    /// With beta = 0 the filter is linear: its step response is `1 − (1 − α)^k` and its gain at frequency `f` is
    /// `α / |1 − (1 − α)·e^(−jω)|`, `ω = 2π·f/fps` — whatever `derivativeCutoff` is.
    func testZeroBetaHasTheClosedFormStepAndFrequencyResponse() {
        let fps = 120.0
        let alpha = OneEuroFilter.alpha(cutoff: 5, interval: 1 / fps)
        for derivativeCutoff in [0.5, 4, 50] {
            var filter = OneEuroFilter(minCutoff: 5, beta: 0, derivativeCutoff: derivativeCutoff)
            _ = filter.filter(0, timestamp: 0)
            for k in 1...60 {
                // Timestamps are multiples of 2⁻⁷ s here, so every interval is exactly equal.
                XCTAssertEqual(filter.filter(1, timestamp: Double(k) / 128), 1 - pow(1 - OneEuroFilter.alpha(cutoff: 5, interval: 1.0 / 128), Double(k)),
                               accuracy: 1e-13, "step \(k)")
            }
        }
        for frequency in [1.0, 3, 5, 12, 40] {
            let count = 1200
            let times = (0..<count).map { Double($0) / fps }
            let input = times.map { sin(2 * Double.pi * frequency * $0) }
            let parameters = OneEuroFilter.Parameters(minCutoff: 5, beta: 0, derivativeCutoff: 1)
            let output = OneEuroFilter.smooth(input, timestamps: times, parameters: parameters, mode: .causal)
            let omega = 2 * Double.pi * frequency / fps
            let expectedGain = alpha / (1 - 2 * (1 - alpha) * cos(omega) + (1 - alpha) * (1 - alpha)).squareRoot()
            let expectedPhase = -Angles.degrees(fromRadians: atan2((1 - alpha) * sin(omega), 1 - (1 - alpha) * cos(omega)))
            let fitted = MathTestSupport.sinusoidFit(output, frequency: frequency, sampleRate: fps, range: 480..<1200)   // 6 s: whole cycles
            XCTAssertEqual(fitted.amplitude, expectedGain, accuracy: 1e-6, "\(frequency) Hz")
            XCTAssertEqual(fitted.phaseDegrees, expectedPhase, accuracy: 1e-4, "\(frequency) Hz")
            // The paper's alpha is a backward-Euler RC filter, so `minCutoff` is the −3 dB point only approximately:
            // 0.666 (−3.5 dB) for 5 Hz at 120 fps, tending to 0.7071 as the frame rate grows.
            if frequency == 5 {
                XCTAssertEqual(fitted.amplitude, 0.666, accuracy: 0.001)
                let fast = OneEuroFilter.alpha(cutoff: 5, interval: 1.0 / 12000)
                let fastOmega = 2 * Double.pi * 5 / 12000
                XCTAssertEqual(fast / (1 - 2 * (1 - fast) * cos(fastOmega) + (1 - fast) * (1 - fast)).squareRoot(), 0.7071, accuracy: 0.001)
            }
        }
    }

    // MARK: - Invariants of the adaptive filter

    /// Dimensional analysis: `minCutoff` and `derivativeCutoff` are frequencies and `beta` is 1/(signal unit) —
    /// it carries no time unit. Playing the same samples `c` times slower with both cutoffs divided by `c` and
    /// `beta` untouched must therefore give identical output.
    func testTimeStretchingWithRescaledCutoffsChangesNothing() {
        let values = noisyWalk(count: 150, seed: 74)
        let times = values.indices.map { Double($0) / 64 }          // exact binary fractions
        let reference = OneEuroFilter.smooth(values, timestamps: times,
                                             parameters: .init(minCutoff: 2, beta: 0.5, derivativeCutoff: 3), mode: .causal)
        for stretch in [0.25, 4.0, 8.0] {
            let stretched = OneEuroFilter.smooth(values, timestamps: times.map { $0 * stretch },
                                                 parameters: .init(minCutoff: 2 / stretch, beta: 0.5, derivativeCutoff: 3 / stretch),
                                                 mode: .causal)
            for index in values.indices { XCTAssertEqual(stretched[index], reference[index], accuracy: 1e-12, "stretch \(stretch)") }
        }
    }

    /// The output is a convex combination of the input and the previous output, so it can never leave the range
    /// of the samples seen so far, and it is odd in the signal: filtering `−x` gives `−filter(x)`.
    func testOutputStaysWithinTheRunningRangeAndIsOddInTheSignal() {
        let values = noisyWalk(count: 400, seed: 75)
        let times = values.indices.map { Double($0) / 240 }
        for parameters in [OneEuroFilter.Parameters.recommended(fps: 240), .recommended(fps: 240, mode: .zeroPhase),
                           .init(minCutoff: 0.2, beta: 500, derivativeCutoff: 0.3)] {
            let output = OneEuroFilter.smooth(values, timestamps: times, parameters: parameters, mode: .causal)
            var low = values[0]
            var high = values[0]
            for index in values.indices {
                low = min(low, values[index])
                high = max(high, values[index])
                XCTAssertGreaterThanOrEqual(output[index], low - 1e-12)
                XCTAssertLessThanOrEqual(output[index], high + 1e-12)
            }
            let negated = OneEuroFilter.smooth(values.map { -$0 }, timestamps: times, parameters: parameters, mode: .causal)
            XCTAssertEqual(negated, output.map { -$0 })
        }
    }

    /// `.zeroPhase` is defined as: causal pass, reverse, causal pass, reverse. Composing it from the causal mode
    /// (with mirrored timestamps) must give the same numbers, including across a dropped frame.
    func testZeroPhaseIsTheCausalPassRunForwardThenBackward() {
        let values = noisyWalk(count: 120, seed: 76)
        var times = values.indices.map { Double($0) / 64 }
        for index in 60..<times.count { times[index] += 3.0 / 64 }          // a gap of three missing frames
        let parameters = OneEuroFilter.Parameters(minCutoff: 6, beta: 2, derivativeCutoff: 4)
        let forward = OneEuroFilter.smooth(values, timestamps: times, parameters: parameters, mode: .causal)
        let end = times[times.count - 1]
        let mirroredTimes: [Double] = times.reversed().map { end - $0 }
        let backward = OneEuroFilter.smooth(forward.reversed(), timestamps: mirroredTimes, parameters: parameters, mode: .causal)
        let composed: [Double] = backward.reversed()
        let zeroPhase = OneEuroFilter.smooth(values, timestamps: times, parameters: parameters, mode: .zeroPhase)
        for index in values.indices { XCTAssertEqual(zeroPhase[index], composed[index], accuracy: 1e-12, "sample \(index)") }
        XCTAssertNotEqual(zeroPhase, forward)
        // A time-symmetric bump stays symmetric: no lag in either direction (beta 0 makes both passes linear).
        let bump = (0..<161).map { exp(-pow(Double($0 - 80) / 12, 2)) }
        let bumpTimes = bump.indices.map { Double($0) / 64 }
        let smoothed = OneEuroFilter.smooth(bump, timestamps: bumpTimes, parameters: .init(minCutoff: 3, beta: 0, derivativeCutoff: 1), mode: .zeroPhase)
        XCTAssertEqual(smoothed.indices.max { smoothed[$0] < smoothed[$1] }, 80, "peak stays on its sample")
        for offset in 1...40 { XCTAssertEqual(smoothed[80 + offset], smoothed[80 - offset], accuracy: 2e-3) }
        let causal = OneEuroFilter.smooth(bump, timestamps: bumpTimes, parameters: .init(minCutoff: 3, beta: 0, derivativeCutoff: 1), mode: .causal)
        XCTAssertGreaterThan(causal.indices.max { causal[$0] < causal[$1] } ?? 0, 81, "one causal pass delays the peak")
    }
}
