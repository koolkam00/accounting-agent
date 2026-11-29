import Foundation

extension SignalProcessing {
    /// Orders the Butterworth design supports.
    public static let butterworthSupportedOrders = 1...8

    /// Smallest `cutoffHz / sampleRateHz` that `butterworthLowPassFiltFilt` will filter: 1e-6 (0.00024 Hz at
    /// 240 fps — far below anything a clip of a runner can use). Measured against an extended-precision run of the
    /// same algorithm, the double-precision result is exact to about 1e-10 of the signal at a ratio of 1e-4 and
    /// 4e-7 at 1e-6; below that the error grows quickly and the output turns into NaN near a ratio of 1e-10.
    public static let butterworthMinimumCutoffRatio = 1e-6

    /// Edge padding used by `butterworthLowPassFiltFilt`, in samples: `3·(order + 1)`, the default of
    /// `scipy.signal.filtfilt`. The input must be LONGER than this to be filtered.
    public static func butterworthPadLength(order: Int) -> Int {
        3 * (order + 1)
    }

    /// Zero-phase Butterworth low-pass (the biomechanics standard for joint-angle curves, spec §4.6).
    ///
    /// **Design.** An analogue Butterworth prototype of the given order, mapped to a digital filter by the
    /// bilinear transform with frequency pre-warping (`K = tan(π·cutoff / sampleRate)`), so the digital filter's
    /// −3 dB point is exactly `cutoffHz`. It is realised as a cascade of second-order sections (order 2 = one
    /// biquad, order 4 = two; an odd order adds one first-order section), which stays well conditioned at low
    /// cutoff ratios.
    ///
    /// **Zero phase.** The cascade is run forward, then backward over its own output (`filtfilt`). The phase
    /// shifts cancel, so peaks are not delayed; the magnitude response is applied twice, so the effective filter
    /// has twice the order and its gain AT `cutoffHz` is 0.5 (−6 dB), not 0.707. Choose the cutoff with that in mind.
    ///
    /// **Edges.** As in `scipy.signal.filtfilt` defaults: the series is extended at both ends by
    /// `butterworthPadLength(order:)` samples of odd reflection (`2·x[0] − x[k]`), and each pass starts from the
    /// steady state for its first padded sample, which removes the start-up transient.
    ///
    /// **When nothing is filtered.** The input is returned UNCHANGED — never a crash, never a partial result — when
    /// - `x.count ≤ butterworthPadLength(order:)` (too short to pad: 9 samples for order 2, 15 for order 4);
    /// - `cutoffHz ≥ sampleRateHz / 2` (at or above Nyquist there is nothing to remove);
    /// - `cutoffHz < sampleRateHz · butterworthMinimumCutoffRatio` (the poles sit so close to z = 1 that
    ///   double-precision sections stop being accurate, and eventually produce NaN);
    /// - `cutoffHz` or `sampleRateHz` is not a positive finite number, or `order` is outside 1…8;
    /// - any sample is non-finite (an IIR filter would smear one NaN over the whole series), or the samples are so
    ///   large that the arithmetic overflows.
    public static func butterworthLowPassFiltFilt(_ x: [Double], cutoffHz: Double, sampleRateHz: Double, order: Int = 2) -> [Double] {
        guard butterworthSupportedOrders.contains(order),
              cutoffHz.isFinite, sampleRateHz.isFinite, cutoffHz > 0, sampleRateHz > 0, cutoffHz < sampleRateHz / 2,
              cutoffHz >= sampleRateHz * butterworthMinimumCutoffRatio,
              x.allSatisfy(\.isFinite) else { return x }
        let padLength = butterworthPadLength(order: order)
        guard x.count > padLength, let first = x.first, let last = x.last else { return x }
        let sections = butterworthLowPassSections(order: order, cutoffHz: cutoffHz, sampleRateHz: sampleRateHz)

        // Odd-reflection padding.
        var extended = [Double]()
        extended.reserveCapacity(x.count + 2 * padLength)
        for offset in stride(from: padLength, through: 1, by: -1) { extended.append(2 * first - x[offset]) }
        extended.append(contentsOf: x)
        for offset in 1...padLength { extended.append(2 * last - x[x.count - 1 - offset]) }

        runCascade(sections, over: &extended)
        extended.reverse()
        runCascade(sections, over: &extended)
        extended.reverse()
        let filtered = Array(extended[padLength..<(padLength + x.count)])
        return filtered.allSatisfy(\.isFinite) ? filtered : x
    }

    // MARK: - Internals

    /// One second-order section `H(z) = (b0 + b1·z⁻¹ + b2·z⁻²) / (1 + a1·z⁻¹ + a2·z⁻²)`.
    struct Biquad: Equatable {
        var b0: Double
        var b1: Double
        var b2: Double
        var a1: Double
        var a2: Double

        var gainAtDC: Double { (b0 + b1 + b2) / (1 + a1 + a2) }
    }

    /// Butterworth low-pass as cascaded sections. Poles of the unit-cutoff prototype sit on the unit circle at
    /// angles `π·(order − 2k − 1) / (2·order)` from the negative real axis, `k = 0 ..< order/2`; each conjugate
    /// pair gives `s² + s/Q + 1` with `1/Q = 2·cos(angle)`, and an odd order adds the real pole `s + 1`.
    static func butterworthLowPassSections(order: Int, cutoffHz: Double, sampleRateHz: Double) -> [Biquad] {
        let k = tan(Double.pi * cutoffHz / sampleRateHz)
        var sections = [Biquad]()
        for pair in 0..<(order / 2) {
            let angle = Double.pi * Double(order - 2 * pair - 1) / Double(2 * order)
            let inverseQ = 2 * cos(angle)
            let norm = 1 / (1 + k * inverseQ + k * k)
            let b0 = k * k * norm
            sections.append(Biquad(b0: b0, b1: 2 * b0, b2: b0, a1: 2 * (k * k - 1) * norm, a2: (1 - k * inverseQ + k * k) * norm))
        }
        if order % 2 == 1 {
            let b0 = k / (1 + k)
            sections.append(Biquad(b0: b0, b1: b0, b2: 0, a1: (k - 1) / (k + 1), a2: 0))
        }
        return sections
    }

    /// Runs every section over `signal` in place (transposed direct form II), each starting in the steady state
    /// it would have reached had the input always been `signal[0]` (scipy's `lfilter_zi` scaled by the first sample).
    static func runCascade(_ sections: [Biquad], over signal: inout [Double]) {
        guard var level = signal.first else { return }
        for section in sections {
            let gain = section.gainAtDC
            var z1 = (gain - section.b0) * level
            var z2 = (section.b2 - section.a2 * gain) * level
            for index in signal.indices {
                let input = signal[index]
                let output = section.b0 * input + z1
                z1 = section.b1 * input - section.a1 * output + z2
                z2 = section.b2 * input - section.a2 * output
                signal[index] = output
            }
            level *= gain
        }
    }
}
