import Foundation

/// Why a metric's confidence is what it is. Each maps to one line of plain copy (MetricsKit).
public enum ConfidenceReason: String, Codable, Sendable, CaseIterable, Hashable {
    case looseClothingHip
    case fewSteps
    case lowFps
    case noFootModel
    case poorPerpendicularity
    case importedClip
    case speedUnknown
    case lowKeypointConfidence
    case lowShoulderConfidence
    case lowHipConfidence
    case highStepVariability
    case scaleUncertain
    case runnerTooSmall
    case unsteadyCamera
    case gravityUnknown
    /// S8 at 60 fps: "Estimate ±17 ms".
    case contactTimeEstimate
    /// S13 with a single direction filmed.
    case singleDirection
    case noStandingCalibration
    /// The clip's view cannot see this metric.
    case viewCannotSeeMetric
}

public struct ConfidenceComponents: Codable, Sendable, Equatable {
    /// (a) mean keypoint confidence of the joints the metric uses, in its critical frames.
    public var keypoints: Double
    /// (b) valid steps ÷ required steps, capped at 1.
    public var steps: Double
    /// (c) capture quality score.
    public var capture: Double
    /// (d) 1 − normalized between-step coefficient of variation.
    public var consistency: Double

    public init(keypoints: Double, steps: Double, capture: Double, consistency: Double) {
        self.keypoints = keypoints
        self.steps = steps
        self.capture = capture
        self.consistency = consistency
    }

    /// §4.7: `0.4·min(a,b,c,d) + 0.6·mean(a,b,c,d)`, each term clamped to 0…1.
    public var score: Double {
        let terms = [keypoints, steps, capture, consistency].map { min(1, max(0, $0)) }
        let mean = terms.reduce(0, +) / Double(terms.count)
        return 0.4 * (terms.min() ?? 0) + 0.6 * mean
    }
}

public struct ConfidenceAssessment: Codable, Sendable, Equatable {
    /// Final tier, after caps.
    public var tier: ConfidenceTier
    /// Tier from the score alone, before fps / FootPose / view caps.
    public var uncappedTier: ConfidenceTier
    public var score: Double
    public var components: ConfidenceComponents?
    public var reasons: [ConfidenceReason]

    public init(tier: ConfidenceTier, uncappedTier: ConfidenceTier? = nil, score: Double, components: ConfidenceComponents? = nil, reasons: [ConfidenceReason] = []) {
        self.tier = tier
        self.uncappedTier = uncappedTier ?? tier
        self.score = score
        self.components = components
        self.reasons = reasons
    }

    public static func notReported(_ reasons: [ConfidenceReason]) -> ConfidenceAssessment {
        ConfidenceAssessment(tier: .notReported, score: 0, components: nil, reasons: reasons)
    }
}

public struct ValueInterval: Codable, Sendable, Equatable {
    public var lower: Double
    public var upper: Double

    public init(lower: Double, upper: Double) {
        self.lower = min(lower, upper)
        self.upper = max(lower, upper)
    }

    public var width: Double { upper - lower }
    public func contains(_ value: Double) -> Bool { value >= lower && value <= upper }
}

public enum BandSource: String, Codable, Sendable, CaseIterable {
    /// Speed-aware reference band from bands.json.
    case population
    /// The runner's rolling band: median ± 1.5 × IQR of their last 6 comparable sessions.
    case personal
}

/// The band a value was judged against. After 3 comparable sessions the personal band is primary
/// and the population band becomes secondary.
public struct AppliedBand: Codable, Sendable, Equatable {
    public var primary: ValueInterval
    public var source: BandSource
    public var secondary: ValueInterval?
    /// One or two grades, e.g. [.b, .c] for a "B/C" row.
    public var grades: [EvidenceGrade]

    public init(primary: ValueInterval, source: BandSource, secondary: ValueInterval? = nil, grades: [EvidenceGrade]) {
        self.primary = primary
        self.source = source
        self.secondary = secondary
        self.grades = grades
    }

    /// The weakest grade attached to the band; used whenever a single grade is needed.
    public var weakestGrade: EvidenceGrade? { grades.min() }
    public var gradeLabel: String { grades.map(\.rawValue).joined(separator: "/") }
}

/// Extra facts about a value that are not a number or a status.
public enum MetricAnnotation: Codable, Sendable, Equatable, Hashable {
    /// S9 pattern. Descriptive only.
    case footStrike(FootStrikePattern)
    /// S8 at 60 fps: shown as "Estimate ±17 ms".
    case estimatePlusMinus(Double)
    /// [F] metric computed from the ankle because heel/toe keypoints were unavailable.
    case ankleFallback
    /// S2 above its flag threshold (> 30 %LL).
    case flaggedOverstride
    /// S3 above 12°.
    case reaching
    /// S4 below 8°.
    case stiffLanding
    /// S6 below 0°.
    case backwardLean
    /// R3 crossover: the foot lands across the midline.
    case crossover
    /// Speed was unknown, so the 3.3 m/s band row was used.
    case defaultSpeedBand
}

/// One reported quantity with everything needed to show it honestly.
public struct MetricValue: Codable, Sendable, Equatable, Identifiable {
    public var metric: MetricID
    /// Canonical unit (`metric.unit`). `nil` exactly when `confidence.tier == .notReported`.
    public var value: Double?
    /// S2 only: the same distance in centimetres (canonical is %LL).
    public var secondaryValue: Double?
    /// Bootstrap 95 % interval over steps. Only given with ≥ 5 valid steps: with fewer, a percentile bootstrap of
    /// the median covers far less than 95 % (about 76 % at 3 steps, 87 % at 4), so showing it would overstate certainty.
    public var interval95: ValueInterval?
    public var iqr: Double?
    public var validStepCount: Int
    public var confidence: ConfidenceAssessment
    public var band: AppliedBand?
    /// `.notMeasured` when there is no value, no band, or confidence is low.
    public var status: BandStatus
    /// `max(0, |value − nearest edge|) / bandWidth`; 0 inside the band or when not measured.
    public var distanceOutside: Double
    public var annotations: [MetricAnnotation]

    public init(metric: MetricID, value: Double?, secondaryValue: Double? = nil, interval95: ValueInterval? = nil, iqr: Double? = nil,
                validStepCount: Int, confidence: ConfidenceAssessment, band: AppliedBand? = nil, status: BandStatus = .notMeasured,
                distanceOutside: Double = 0, annotations: [MetricAnnotation] = []) {
        self.metric = metric
        self.value = value
        self.secondaryValue = secondaryValue
        self.interval95 = interval95
        self.iqr = iqr
        self.validStepCount = validStepCount
        self.confidence = confidence
        self.band = band
        self.status = status
        self.distanceOutside = distanceOutside
        self.annotations = annotations
    }

    public var id: MetricID { metric }
    public var isReported: Bool { value != nil && confidence.tier != .notReported }
    /// Low-confidence values never get a status chip and never feed the Focus.
    public var showsStatus: Bool { isReported && confidence.tier >= .medium && status != .notMeasured }

    public static func notReported(_ metric: MetricID, reasons: [ConfidenceReason], validStepCount: Int = 0) -> MetricValue {
        MetricValue(metric: metric, value: nil, validStepCount: validStepCount, confidence: .notReported(reasons))
    }
}

// MARK: - Comparison

public enum ComparabilityIssue: String, Codable, Sendable, CaseIterable, Hashable {
    case differentView
    case differentEnvironment
    case differentNearSide
    case speedDiffers
    case frameRateTierDiffers
    case importedClip
    case perpendicularityDiffers
    case analysisVersionDiffers
    case speedUnknown
}

public struct ComparabilityAssessment: Codable, Sendable, Equatable {
    /// Any blocker makes the pair `notComparable`.
    public var blockers: [ComparabilityIssue]
    /// Shown as caveats; verdicts are still given.
    public var cautions: [ComparabilityIssue]

    public init(blockers: [ComparabilityIssue] = [], cautions: [ComparabilityIssue] = []) {
        self.blockers = blockers
        self.cautions = cautions
    }

    public var isComparable: Bool { blockers.isEmpty }
}

public struct MetricComparison: Codable, Sendable, Equatable, Identifiable {
    public var metric: MetricID
    public var before: Double?
    public var after: Double?
    /// `after − before`.
    public var delta: Double?
    /// Smallest real change used for the verdict, canonical unit.
    public var minimumDetectableChange: Double?
    /// `nil` = no verdict (a value is missing or low-confidence in either session).
    public var verdict: ComparisonVerdict?

    public init(metric: MetricID, before: Double?, after: Double?, delta: Double?, minimumDetectableChange: Double?, verdict: ComparisonVerdict?) {
        self.metric = metric
        self.before = before
        self.after = after
        self.delta = delta
        self.minimumDetectableChange = minimumDetectableChange
        self.verdict = verdict
    }

    public var id: MetricID { metric }
}

public struct SessionComparison: Codable, Sendable, Equatable {
    public var beforeSessionID: UUID
    public var afterSessionID: UUID
    public var comparability: ComparabilityAssessment
    public var metrics: [MetricComparison]

    public init(beforeSessionID: UUID, afterSessionID: UUID, comparability: ComparabilityAssessment, metrics: [MetricComparison]) {
        self.beforeSessionID = beforeSessionID
        self.afterSessionID = afterSessionID
        self.comparability = comparability
        self.metrics = metrics
    }
}

// MARK: - Focus

public enum FocusDirection: String, Codable, Sendable, CaseIterable {
    case aboveBand
    case belowBand
}

public struct FocusItem: Codable, Sendable, Equatable, Identifiable {
    public var metric: MetricID
    public var direction: FocusDirection
    public var distanceOutside: Double
    /// Ranking score; only meaningful for ordering within one session.
    public var score: Double

    public init(metric: MetricID, direction: FocusDirection, distanceOutside: Double, score: Double) {
        self.metric = metric
        self.direction = direction
        self.distanceOutside = distanceOutside
        self.score = score
    }

    public var id: MetricID { metric }
}

public enum FocusState: String, Codable, Sendable, CaseIterable {
    /// One or two priorities.
    case priorities
    /// Enough confident metrics, none outside its band.
    case nothingStandsOut
    /// Too few metrics at medium confidence or better to pick honestly.
    case notEnoughConfidence
}

/// The one or two priorities for a session. Replaces any composite score.
public struct FocusSelection: Codable, Sendable, Equatable {
    public var state: FocusState
    public var items: [FocusItem]

    public init(state: FocusState, items: [FocusItem] = []) {
        self.state = state
        self.items = items
    }

    public static let maximumItems = 2
}
