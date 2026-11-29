import Core
import Foundation

/// Builds `CaptureQuality`, term (c) of the confidence model (spec §4.7: "the capture quality score
/// (perpendicularity, fps tier, runner size in frame, steadiness)").
///
/// A term that could not be measured is not assumed to be perfect: it gets `unknownTermValue`, which lowers
/// confidence without sinking it (the honest middle).
public struct CaptureQualityScorer: Sendable, Equatable {
    /// Runner height as a share of picture height at which the runner-size term reaches 1.
    public static let runnerShareForFullSize = 0.30
    /// Value of a term that could not be measured.
    public static let unknownTermValue = 0.5

    public init() {}

    /// What was measured about a capture. `nil` = not measured.
    public struct Input: Sendable, Equatable {
        public var perpendicularity: PerpendicularityEstimate?
        public var nominalFPS: Double
        /// Runner body height ÷ picture height.
        public var runnerHeightShare: Double?
        /// Mean steadiness (0…1) over the recording.
        public var steadiness: Double?

        public init(perpendicularity: PerpendicularityEstimate?, nominalFPS: Double, runnerHeightShare: Double?, steadiness: Double?) {
            self.perpendicularity = perpendicularity
            self.nominalFPS = nominalFPS
            self.runnerHeightShare = runnerHeightShare
            self.steadiness = steadiness
        }
    }

    public func quality(for input: Input) -> CaptureQuality {
        CaptureQuality(
            perpendicularity: input.perpendicularity.map { Self.clamped($0.score) } ?? Self.unknownTermValue,
            frameRate: CaptureQuality.frameRateTerm(for: FPSTier(fps: input.nominalFPS)),
            runnerSize: input.runnerHeightShare.map(Self.runnerSizeTerm) ?? Self.unknownTermValue,
            steadiness: input.steadiness.map(Self.clamped) ?? Self.unknownTermValue)
    }

    /// `min(1, share / 0.30)`: a runner 30 % of the picture height or taller scores 1; smaller scores in proportion.
    public static func runnerSizeTerm(forHeightShare share: Double) -> Double {
        guard share.isFinite else { return 0 }
        return clamped(share / runnerShareForFullSize)
    }

    static func clamped(_ value: Double) -> Double {
        value.isFinite ? min(1, max(0, value)) : 0
    }
}
