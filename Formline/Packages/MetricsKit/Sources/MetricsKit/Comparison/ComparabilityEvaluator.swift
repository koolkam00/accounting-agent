import Core
import Foundation

/// Decides whether two sessions were filmed under conditions close enough for their numbers to be compared.
///
/// **Blockers** (the pair is `notComparable`): different camera view, different environment (treadmill vs
/// outdoor), running speeds more than 10 % apart.
/// **Cautions** (verdicts are still given, with a caveat): different frame-rate tier, different near side,
/// either clip imported, noticeably different perpendicularity, different analysis version, speed unknown in
/// either session.
public struct ComparabilityEvaluator: Sendable {
    /// The two thresholds of the rule (both are recorded assumptions).
    public struct Configuration: Sendable, Equatable {
        /// Speeds further apart than this share of their mean block the comparison (0.10 = 10 %).
        public var speedTolerance: Double
        /// A difference in `CaptureQuality.perpendicularity` above this is a caution.
        public var perpendicularityTolerance: Double

        public init(speedTolerance: Double = 0.10, perpendicularityTolerance: Double = 0.15) {
            self.speedTolerance = speedTolerance
            self.perpendicularityTolerance = perpendicularityTolerance
        }
    }

    /// The facts about one session that comparability depends on. Exists so a clip that has not been analysed
    /// yet (the one a personal baseline is being built for) can be compared with finished sessions.
    public struct Snapshot: Sendable, Equatable {
        public var view: CameraView
        public var environment: CaptureEnvironment
        public var fpsTier: FPSTier
        public var isImported: Bool
        public var perpendicularity: Double
        /// Body sides that faced the camera (two for an out-and-back clip). Empty = unknown.
        public var nearSides: Set<BodySide>
        public var speedMetersPerSecond: Double?
        /// `nil` = not analysed yet; never a caution.
        public var version: AnalysisVersion?

        public init(view: CameraView, environment: CaptureEnvironment, fpsTier: FPSTier, isImported: Bool, perpendicularity: Double,
                    nearSides: Set<BodySide>, speedMetersPerSecond: Double?, version: AnalysisVersion?) {
            self.view = view
            self.environment = environment
            self.fpsTier = fpsTier
            self.isImported = isImported
            self.perpendicularity = perpendicularity
            self.nearSides = nearSides
            self.speedMetersPerSecond = speedMetersPerSecond
            self.version = version
        }

        /// A clip that has been captured but not analysed.
        public init(capture: CaptureMetadata, speedMetersPerSecond: Double?) {
            self.init(view: capture.view, environment: capture.environment, fpsTier: capture.fpsTier, isImported: capture.isImported,
                      perpendicularity: capture.quality.perpendicularity,
                      nearSides: capture.fingerprint.nearSide.map { [$0] } ?? [],
                      speedMetersPerSecond: speedMetersPerSecond, version: nil)
        }

        /// A finished analysis. Speed is the gait analysis's, else the reported S11 value.
        public init(session: SessionAnalysis) {
            var sides = Set(session.gait.passes.compactMap(\.nearSide))
            if sides.isEmpty, let side = session.capture.fingerprint.nearSide { sides = [side] }
            self.init(view: session.capture.view, environment: session.capture.environment, fpsTier: session.capture.fpsTier,
                      isImported: session.capture.isImported, perpendicularity: session.capture.quality.perpendicularity,
                      nearSides: sides,
                      speedMetersPerSecond: session.speedMetersPerSecond ?? session.value(for: .speed)?.value,
                      version: session.version)
        }
    }

    public let configuration: Configuration

    public init(configuration: Configuration = Configuration()) {
        self.configuration = configuration
    }

    /// Blockers and cautions for a pair of finished sessions. The order of the two does not matter.
    public func assess(_ a: SessionAnalysis, _ b: SessionAnalysis) -> ComparabilityAssessment {
        assess(Snapshot(session: a), Snapshot(session: b))
    }

    /// The rule itself, on the facts of two clips. Issues are listed in `ComparabilityIssue.allCases` order.
    public func assess(_ a: Snapshot, _ b: Snapshot) -> ComparabilityAssessment {
        var blockers: Set<ComparabilityIssue> = []
        var cautions: Set<ComparabilityIssue> = []

        if a.view != b.view { blockers.insert(.differentView) }
        if a.environment != b.environment { blockers.insert(.differentEnvironment) }
        if let speedA = usable(a.speedMetersPerSecond), let speedB = usable(b.speedMetersPerSecond) {
            // "More than 10 % apart", relative to the mean of the two. The factor absorbs rounding, so a pair that
            // is exactly 10 % apart is still comparable.
            let limit = configuration.speedTolerance * (speedA + speedB) / 2
            if abs(speedA - speedB) > limit * (1 + 1e-9) { blockers.insert(.speedDiffers) }
        } else {
            cautions.insert(.speedUnknown)
        }

        if a.fpsTier != b.fpsTier { cautions.insert(.frameRateTierDiffers) }
        if !a.nearSides.isEmpty, !b.nearSides.isEmpty, a.nearSides != b.nearSides { cautions.insert(.differentNearSide) }
        if a.isImported || b.isImported { cautions.insert(.importedClip) }
        if abs(a.perpendicularity - b.perpendicularity) > configuration.perpendicularityTolerance { cautions.insert(.perpendicularityDiffers) }
        if let versionA = a.version, let versionB = b.version, versionA != versionB { cautions.insert(.analysisVersionDiffers) }

        // Fixed order, so the same pair always lists its issues the same way.
        return ComparabilityAssessment(blockers: ComparabilityIssue.allCases.filter(blockers.contains),
                                       cautions: ComparabilityIssue.allCases.filter(cautions.contains))
    }

    private func usable(_ speed: Double?) -> Double? {
        guard let speed, speed.isFinite, speed > 0 else { return nil }
        return speed
    }
}
