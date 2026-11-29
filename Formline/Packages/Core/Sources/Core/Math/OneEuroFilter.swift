import Foundation

/// The 1-€ filter: a first-order low-pass whose cutoff rises with the signal's speed, so a joint that is still is
/// smoothed hard (little jitter) and a joint that moves fast is smoothed lightly (little lag).
///
/// Casiez, Roussel & Vogel, "1€ Filter: A Simple Speed-based Low-pass Filter for Noisy Input in Interactive
/// Systems", CHI 2012, Algorithm 1 (the same update equations as the authors' published reference code):
/// ```
/// dx  = (x − x̂₍prev₎) / Δt                 (0 for the first sample; x̂ is the previous FILTERED value)
/// d̂x  = lowpass(dx,  α(derivativeCutoff))
/// fc  = minCutoff + beta · |d̂x|
/// x̂   = lowpass(x,   α(fc))                  with α(f) = 1 / (1 + τ/Δt), τ = 1 / (2π·f)
/// ```
/// `Δt` comes from the timestamps, so dropped frames and variable frame rates are handled.
///
/// One instance filters one scalar channel (e.g. one joint's x). It is a value type: copy it to fork the state.
public struct OneEuroFilter: Sendable, Equatable {
    /// How the filter is applied; the best parameters differ between the two (see `Parameters.recommended`).
    public enum Mode: String, Sendable, CaseIterable, Codable {
        /// One forward pass, sample by sample. Usable live; output lags the input by about `1/(2π·fc)` seconds.
        case causal
        /// Forward pass then a backward pass over its output. Offline only; the two lags cancel.
        case zeroPhase
    }

    /// The tuning this filter was created with (already clamped to usable values).
    public let parameters: Parameters
    private var previous: Sample?

    private struct Sample: Sendable, Equatable {
        var time: TimeInterval
        var value: Double
        var derivative: Double
    }

    /// - Parameters:
    ///   - minCutoff: cutoff in Hz when the signal is not moving. Lower = less jitter at rest, more lag at onset.
    ///   - beta: cutoff gained per unit of speed, in Hz per (signal unit / second). Higher = less lag when moving.
    ///     It depends on the signal's units — see `Parameters.scaled(forSignalUnitsPerLegLength:)`.
    ///   - derivativeCutoff: cutoff in Hz of the low-pass applied to the speed estimate.
    ///
    /// Out-of-range arguments are clamped rather than trapped: cutoffs to ≥ 1e-6 Hz, `beta` to ≥ 0; a non-finite
    /// argument falls back to the paper's neutral value (1 Hz, 0, 1 Hz).
    public init(minCutoff: Double, beta: Double, derivativeCutoff: Double) {
        self.init(parameters: Parameters(minCutoff: minCutoff, beta: beta, derivativeCutoff: derivativeCutoff))
    }

    /// A filter with no history, using `parameters` as they are.
    public init(parameters: Parameters) {
        self.parameters = parameters
    }

    /// Filters the next sample.
    ///
    /// - The first sample is returned unchanged and initialises the state.
    /// - A sample whose timestamp is not later than the previous one is ignored: the previous output is returned
    ///   and the state is untouched (duplicate or out-of-order frames must not divide by zero).
    /// - A non-finite `x` or `timestamp` is returned as-is and does not touch the state, so one bad sample
    ///   cannot poison the rest of the track.
    public mutating func filter(_ x: Double, timestamp: TimeInterval) -> Double {
        guard x.isFinite, timestamp.isFinite else { return x }
        guard let last = previous else {
            previous = Sample(time: timestamp, value: x, derivative: 0)
            return x
        }
        let interval = timestamp - last.time
        guard interval > 0 else { return last.value }
        let rawDerivative = (x - last.value) / interval
        let derivativeAlpha = Self.alpha(cutoff: parameters.derivativeCutoff, interval: interval)
        let derivative = derivativeAlpha * rawDerivative + (1 - derivativeAlpha) * last.derivative
        let cutoff = parameters.minCutoff + parameters.beta * abs(derivative)
        let valueAlpha = Self.alpha(cutoff: cutoff, interval: interval)
        let value = valueAlpha * x + (1 - valueAlpha) * last.value
        previous = Sample(time: timestamp, value: value, derivative: derivative)
        return value
    }

    /// Forgets all history; the next sample is handled as the first. Call it after a gap between passes.
    public mutating func reset() {
        previous = nil
    }

    /// The most recent output, if any.
    public var lastValue: Double? { previous?.value }

    /// Smoothing factor of a first-order low-pass with the given cutoff at sampling interval `interval`:
    /// `α = 1 / (1 + τ/Δt)`, `τ = 1/(2π·cutoff)`. 0 < α ≤ 1; α → 1 (no smoothing) as the cutoff or the interval grows.
    public static func alpha(cutoff: Double, interval: TimeInterval) -> Double {
        let timeConstant = 1 / (2 * Double.pi * cutoff)
        return 1 / (1 + timeConstant / interval)
    }

    /// Filters a whole recorded series.
    ///
    /// `.causal` is exactly a loop over `filter(_:timestamp:)`. `.zeroPhase` then runs a second, fresh filter
    /// backwards over the first pass's output, which cancels the lag (to first order — the filter is adaptive, so
    /// this is not an exact linear-phase result) at the price of smoothing twice. Use `.zeroPhase` whenever the whole
    /// clip is available: on gait-like trajectories it roughly halves the error of a causal pass
    /// (see `Parameters.recommended(fps:mode:)`).
    ///
    /// Samples keep their positions 1:1. Returns `values` unchanged when the two arrays differ in length.
    public static func smooth(_ values: [Double], timestamps: [TimeInterval], parameters: Parameters, mode: Mode = .zeroPhase) -> [Double] {
        guard values.count == timestamps.count else { return values }
        var forward = OneEuroFilter(parameters: parameters)
        var output = values
        for index in values.indices {
            output[index] = forward.filter(values[index], timestamp: timestamps[index])
        }
        guard mode == .zeroPhase else { return output }
        var backward = OneEuroFilter(parameters: parameters)
        for index in values.indices.reversed() {
            // Negated timestamps ascend when walked backwards.
            output[index] = backward.filter(output[index], timestamp: -timestamps[index])
        }
        return output
    }

    /// Smooths one coordinate of one joint with the tuning recommended for the clip. This is the one-call form:
    /// it cannot pair a parameter table with the wrong mode, and it cannot forget the unit scaling.
    ///
    /// Same as `smooth(values, timestamps:, parameters: .recommended(fps:mode:).scaled(forSignalUnitsPerLegLength:), mode:)`.
    /// - Parameters:
    ///   - fps: the clip's nominal frame rate. It only selects the tier; the filter itself runs on `timestamps`.
    ///   - signalUnitsPerLegLength: the runner's leg length in the units of `values` — the leg length in PIXELS
    ///     for image coordinates, 1 for values already expressed in leg lengths.
    ///   - mode: `.zeroPhase` (the default) for a recorded clip; `.causal` only when samples arrive live.
    /// - Returns: `values` unchanged when the scale is not a positive finite number (without it no tuning can be
    ///   trusted, and unfiltered is the honest fallback) or when the two arrays differ in length.
    public static func smooth(_ values: [Double], timestamps: [TimeInterval], fps: Double, signalUnitsPerLegLength: Double,
                              mode: Mode = .zeroPhase) -> [Double] {
        guard signalUnitsPerLegLength.isFinite, signalUnitsPerLegLength > 0 else { return values }
        let parameters = Parameters.recommended(fps: fps, mode: mode).scaled(forSignalUnitsPerLegLength: signalUnitsPerLegLength)
        return smooth(values, timestamps: timestamps, parameters: parameters, mode: mode)
    }
}
