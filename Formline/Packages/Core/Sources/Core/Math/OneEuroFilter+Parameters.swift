import Foundation

extension OneEuroFilter {
    /// The three tuning constants of a 1-€ filter. See `recommended(fps:mode:)` for per-frame-rate starting values.
    public struct Parameters: Sendable, Equatable, Hashable {
        /// Cutoff in Hz when the signal is at rest.
        public var minCutoff: Double
        /// Hz of extra cutoff per (signal unit / second) of speed.
        public var beta: Double
        /// Cutoff in Hz of the low-pass on the speed estimate.
        public var derivativeCutoff: Double

        /// Clamps instead of trapping: cutoffs to ≥ 1e-6 Hz, `beta` to ≥ 0; non-finite values become 1 Hz / 0 / 1 Hz.
        public init(minCutoff: Double, beta: Double, derivativeCutoff: Double) {
            self.minCutoff = minCutoff.isFinite ? max(Self.smallestCutoff, minCutoff) : 1
            self.beta = beta.isFinite ? max(0, beta) : 0
            self.derivativeCutoff = derivativeCutoff.isFinite ? max(Self.smallestCutoff, derivativeCutoff) : 1
        }

        static let smallestCutoff = 1e-6

        /// Upper bound, in signal units, on how far a causal pass trails a steady motion: the lag is at most
        /// `speed / (2π·(minCutoff + beta·speed))`, which stays below `1 / (2π·beta)` at every speed.
        /// `nil` when `beta` is 0 (the lag then grows with speed without limit).
        public var maximumSteadyLag: Double? {
            beta > 0 ? 1 / (2 * Double.pi * beta) : nil
        }

        /// The same tuning for a signal measured in other units. `recommended(fps:mode:)` assumes positions in
        /// LEG LENGTHS; for pixel coordinates pass the runner's leg length in pixels (`beta` is divided by it).
        /// A non-positive or non-finite scale returns `self`.
        public func scaled(forSignalUnitsPerLegLength unitsPerLegLength: Double) -> Parameters {
            guard unitsPerLegLength.isFinite, unitsPerLegLength > 0 else { return self }
            return Parameters(minCutoff: minCutoff, beta: beta / unitsPerLegLength, derivativeCutoff: derivativeCutoff)
        }

        /// Starting parameters for one coordinate of one joint of a runner, per frame-rate tier.
        ///
        /// **Units.** `beta` assumes the coordinate is expressed in LEG LENGTHS (so speeds are leg lengths per
        /// second: a hip on a treadmill ≈ 0–1, a swinging foot overground ≈ 8). For pixels use
        /// `scaled(forSignalUnitsPerLegLength:)`; skipping that step makes the filter pass almost everything
        /// through (it fails safe, towards no smoothing). `OneEuroFilter.smooth(_:timestamps:fps:signalUnitsPerLegLength:mode:)`
        /// picks the table for the mode and applies the scaling in one call; prefer it for whole tracks.
        ///
        /// **How the numbers were chosen.** By a grid search minimising the RMS error against noise-free, gait-like
        /// trajectories (hip bounce, knee and ankle swing on a treadmill and overground, a standing joint; runner
        /// speeds 3–5 m/s, white keypoint jitter of 0.5–2 % of leg length) under the constraint that no trajectory
        /// ends up more than about 10 % worse than the unfiltered signal. `OneEuroFilterTuningTests` re-checks the
        /// error levels quoted below on every tier (at 3.3 m/s and 1 % jitter). These are starting points from
        /// SYNTHETIC trajectories; re-tune them against recorded clips once validation footage exists.
        ///
        /// `.causal` — one live pass, where lag is the cost. A running limb moves so far between frames that any
        /// useful smoothing lags by more than the jitter it removes, so these settings only calm joints that are
        /// nearly still (standing calibration, the stance foot) and step aside as soon as a joint moves:
        ///
        /// | tier | minCutoff | beta | derivativeCutoff | why |
        /// |---|---|---|---|---|
        /// | 240 fps | 4 Hz | 64 | 4 Hz | 4 ms frames are highly redundant: at rest jitter drops ≈ 40 %; `beta` 64 caps steady lag at 1/(2π·64) ≈ 0.25 % of leg length |
        /// | 120 fps | 4 Hz | 128 | 4 Hz | twice the motion per frame, so the cutoff must open twice as fast to keep the same lag in frames |
        /// | 60 fps | 4 Hz | 128 | 8 Hz | few frames per stance (≈ 13): the speed estimate must react within 1–2 frames, hence the faster derivative filter |
        /// | below 60 | 4 Hz | 256 | 8 Hz | effectively pass-through while moving; there are too few samples to smooth honestly |
        ///
        /// `.zeroPhase` — offline forward–backward pass (`OneEuroFilter.smooth`), where lag cancels and the cost is
        /// rounding off real peaks. The floor is therefore high (well above the ≈ 3 Hz step frequency and its
        /// harmonics, since the two passes attenuate twice) and `beta` only has to keep fast limbs sharp:
        ///
        /// | tier | minCutoff | beta | derivativeCutoff | why |
        /// |---|---|---|---|---|
        /// | 240 fps | 25 Hz | 0.5 | 4 Hz | noise is spread up to 120 Hz, so a 25 Hz floor already removes most of it (error ≈ 0.4 × jitter) |
        /// | 120 fps | 25 Hz | 1 | 4 Hz | same floor; `beta` doubles because each frame carries twice the motion (≈ 0.5 × jitter) |
        /// | 60 fps | 25 Hz | 2 | 4 Hz | the floor is close to Nyquist (30 Hz), so smoothing is light by design (≈ 0.7 × jitter) |
        /// | below 60 | 40 Hz | 4 | 4 Hz | nearly pass-through: a 30 fps clip cannot be smoothed without flattening the gait cycle |
        ///
        /// Tiers follow `FPSTier(fps:)` (nominal rates such as 59.94 count as 60).
        public static func recommended(fps: Double, mode: Mode = .causal) -> Parameters {
            switch (mode, FPSTier(fps: fps)) {
            case (.causal, .fps240): Parameters(minCutoff: 4, beta: 64, derivativeCutoff: 4)
            case (.causal, .fps120): Parameters(minCutoff: 4, beta: 128, derivativeCutoff: 4)
            case (.causal, .fps60): Parameters(minCutoff: 4, beta: 128, derivativeCutoff: 8)
            case (.causal, .below60): Parameters(minCutoff: 4, beta: 256, derivativeCutoff: 8)
            case (.zeroPhase, .fps240): Parameters(minCutoff: 25, beta: 0.5, derivativeCutoff: 4)
            case (.zeroPhase, .fps120): Parameters(minCutoff: 25, beta: 1, derivativeCutoff: 4)
            case (.zeroPhase, .fps60): Parameters(minCutoff: 25, beta: 2, derivativeCutoff: 4)
            case (.zeroPhase, .below60): Parameters(minCutoff: 40, beta: 4, derivativeCutoff: 4)
            }
        }
    }
}
