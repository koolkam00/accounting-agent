import Core
import Foundation

extension RunnerTracker {
    /// Tuning of the runner-picking heuristic. Every value is a starting point chosen on synthetic clips; none comes
    /// from the spec. Distances are in BODY HEIGHTS (the height of the box around a person's confident joints), so
    /// the same numbers work at every resolution and camera distance.
    public struct Configuration: Sendable, Equatable {
        /// A joint counts as seen from this confidence (0.3 is the spec's critical-frame threshold, §4.6.4).
        public var minimumJointConfidence: Double
        /// How many of Vision's 19 body joints must be seen for a detection to count as a person at all.
        public var minimumConfidentJoints: Int
        /// A person missing for longer than this is treated as gone; whoever appears next is a new person
        /// (for a runner: a new pass). Shorter holes — dropped frames, a moment behind a post — are bridged.
        public var maximumGapSeconds: TimeInterval
        /// A detection continues a person only within this distance of where that person is expected to be …
        public var matchRadiusBodyHeights: Double
        /// … plus this much for every second since the person was last seen.
        public var maximumSpeedBodyHeightsPerSecond: Double
        /// … and only if its height is within this ratio (either way) of the person's height.
        public var minimumHeightRatio: Double
        /// `true` (the default, for analysing a run): people whose legs move outrank people standing still.
        /// `false` (standing calibration): movement is ignored, the largest person wins.
        public var prefersMovingPerson: Bool
        /// Legs count as moving when the ankle's position relative to its hip spreads (standard deviation, both
        /// axes combined) by at least this many body heights. A runner measures about 0.15, someone standing
        /// still about 0.01–0.04 depending on keypoint jitter.
        public var minimumLimbSpread: Double
        /// A person must be watched this long without their legs moving before being called "still".
        public var stillnessEvidenceSeconds: TimeInterval
        /// Memory of the live tracker's movement estimate (a runner who stops is "still" about this much later).
        public var recentMovementSeconds: TimeInterval
        /// Whole clips: a further pass is kept only if its person's height is within this ratio of the main pass.
        /// Live: a moving person takes over from a followed person who is smaller than this share of their height.
        public var minimumPassHeightRatio: Double
        /// Whole clips: a further pass is kept only if it lasts at least this long (shorter ones hold no step).
        public var minimumAdditionalPassSeconds: TimeInterval
        /// Whole clips: a person clearly larger than the one who was largest for longest (that one is under
        /// `minimumPassHeightRatio` of their height) is the runner instead, provided their passes add up to at least
        /// this share of the other's time in view. It keeps someone small who is in the background for the whole
        /// clip from outranking a runner who crosses the picture in a few seconds, while a clearly larger person
        /// seen only briefly (a passer-by near the camera, a detector ghost) still cannot take the clip.
        public var minimumLargerPersonTimeShare: Double

        public init(minimumJointConfidence: Double = 0.3, minimumConfidentJoints: Int = 6,
                    maximumGapSeconds: TimeInterval = 0.5, matchRadiusBodyHeights: Double = 0.5,
                    maximumSpeedBodyHeightsPerSecond: Double = 6, minimumHeightRatio: Double = 0.5,
                    prefersMovingPerson: Bool = true, minimumLimbSpread: Double = 0.07,
                    stillnessEvidenceSeconds: TimeInterval = 0.4, recentMovementSeconds: TimeInterval = 1,
                    minimumPassHeightRatio: Double = 0.6, minimumAdditionalPassSeconds: TimeInterval = 0.2,
                    minimumLargerPersonTimeShare: Double = 0.25) {
            self.minimumJointConfidence = minimumJointConfidence
            self.minimumConfidentJoints = minimumConfidentJoints
            self.maximumGapSeconds = maximumGapSeconds
            self.matchRadiusBodyHeights = matchRadiusBodyHeights
            self.maximumSpeedBodyHeightsPerSecond = maximumSpeedBodyHeightsPerSecond
            self.minimumHeightRatio = minimumHeightRatio
            self.prefersMovingPerson = prefersMovingPerson
            self.minimumLimbSpread = minimumLimbSpread
            self.stillnessEvidenceSeconds = stillnessEvidenceSeconds
            self.recentMovementSeconds = recentMovementSeconds
            self.minimumPassHeightRatio = minimumPassHeightRatio
            self.minimumAdditionalPassSeconds = minimumAdditionalPassSeconds
            self.minimumLargerPersonTimeShare = minimumLargerPersonTimeShare
        }

        /// For the standing calibration step, where the runner is SUPPOSED to stand still: the largest person is
        /// followed and a passer-by who happens to be moving cannot take over.
        public static var standingCalibration: Configuration {
            Configuration(prefersMovingPerson: false)
        }

        /// Fewest leg samples from which a spread is computed at all.
        static let minimumSpreadSamples = 4
    }
}
