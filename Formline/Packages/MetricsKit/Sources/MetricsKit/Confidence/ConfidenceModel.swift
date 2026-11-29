import Core
import Foundation

/// The confidence model of spec §4.7.
///
/// 1. `score = 0.4·min(a,b,c,d) + 0.6·mean(a,b,c,d)`, each term clamped to 0…1:
///    (a) mean keypoint confidence of the joints the metric uses in its critical frames,
///    (b) valid steps ÷ required steps, capped at 1,
///    (c) the capture quality score,
///    (d) 1 − normalised between-step variability (see `consistency`).
/// 2. Tier from the score: ≥ 0.75 high, ≥ 0.5 medium, ≥ 0.3 low, otherwise notReported.
/// 3. Caps and downgrades from the spec tables (`ConfidenceRules` in bands.json) and three general rules that
///    live here (`Configuration`): an imported clip is at most `medium`, fewer valid steps than required is at
///    most `medium`, and a downgrade lowers one tier but never below `low`.
/// 4. `reasons` lists everything that lowered the tier: weak terms of the score and every conditional rule that
///    applied and is stricter than the best tier the row allows.
public struct ConfidenceModel: Sendable {
    /// The rules that are not rows of a spec table (recorded assumptions).
    public struct Configuration: Sendable, Equatable {
        /// `CaptureQuality.perpendicularity` below this is "poor" for the S2 downgrade.
        public var poorPerpendicularityThreshold: Double
        /// A term of the score (or a capture-quality sub-term) below this is named as a reason. 0.5 is the
        /// `medium` boundary of the score.
        public var weakTermThreshold: Double
        /// Imported clips skipped the live gates: never `high`.
        public var importedClipCeiling: ConfidenceTier
        /// Fewer valid steps than required: never `high` (spec S1: "high at … ≥ 6 steps").
        public var fewStepsCeiling: ConfidenceTier

        public init(poorPerpendicularityThreshold: Double = 0.7, weakTermThreshold: Double = 0.5,
                    importedClipCeiling: ConfidenceTier = .medium, fewStepsCeiling: ConfidenceTier = .medium) {
            self.poorPerpendicularityThreshold = poorPerpendicularityThreshold
            self.weakTermThreshold = weakTermThreshold
            self.importedClipCeiling = importedClipCeiling
            self.fewStepsCeiling = fewStepsCeiling
        }
    }

    public let bands: BandsCatalog
    public let configuration: Configuration

    public init(bands: BandsCatalog, configuration: Configuration = Configuration()) {
        self.bands = bands
        self.configuration = configuration
    }

    // MARK: - Terms

    /// Term (b): valid steps ÷ required steps, capped at 1.
    public static func stepsTerm(validSteps: Int, requiredSteps: Int) -> Double {
        guard requiredSteps > 0 else { return 1 }
        return min(1, max(0, Double(validSteps) / Double(requiredSteps)))
    }

    /// Term (d): `1 − min(1, s / w)`, where `s` is the sample standard deviation of the per-step values and `w`
    /// the metric's variability scale (the width of its population band unless the caller gives another).
    ///
    /// The spec says "1 − normalised between-step coefficient of variation". A literal coefficient of variation
    /// (SD ÷ mean) explodes for angles whose mean is near zero (shank angle, trunk lean, foot strike angle), so
    /// the spread is divided by a fixed scale in the metric's own unit instead — the same band width that
    /// `distanceOutside` uses. A spread as large as the whole typical band scores 0.
    ///
    /// - Fewer than 2 values: 0 (consistency cannot be shown, and unknown is not treated as perfect).
    /// - No usable scale: falls back to SD ÷ |median| (a plain coefficient of variation), 1 when that is undefined.
    public static func consistency(stepValues: [Double], scale: Double?) -> Double {
        guard stepValues.count >= 2, let deviation = Stats.standardDeviation(stepValues) else { return 0 }
        if let scale, scale.isFinite, scale > 0 {
            return 1 - min(1, deviation / scale)
        }
        guard let median = Stats.median(stepValues), abs(median) > 0 else { return 1 }
        return 1 - min(1, deviation / abs(median))
    }

    /// The four terms for one metric.
    public func components(for metric: MetricID, evidence: MetricEvidence, conditions: MeasurementConditions) -> ConfidenceComponents {
        let steps = evidence.stepsOverride
            ?? Self.stepsTerm(validSteps: evidence.validSteps, requiredSteps: bands.requiredSteps(for: metric))
        let consistency = evidence.consistencyOverride
            ?? Self.consistency(stepValues: evidence.stepValues, scale: variabilityScale(for: metric, evidence: evidence, conditions: conditions))
        return ConfidenceComponents(keypoints: clamp(evidence.keypointConfidence), steps: clamp(steps),
                                    capture: clamp(conditions.captureQuality.score), consistency: clamp(consistency))
    }

    /// The scale of term (d): the caller's, else the population band width at the session's speed, else the
    /// width of the midfoot interval for the foot strike angle.
    public func variabilityScale(for metric: MetricID, evidence: MetricEvidence, conditions: MeasurementConditions) -> Double? {
        if let scale = evidence.variabilityScale { return scale }
        if let band = bands.populationBand(for: metric, speed: conditions.speedMetersPerSecond) { return band.primary.width }
        if metric == .footStrikeAngle, let thresholds = bands.footStrikeThresholds { return thresholds.midfootWidth }
        return nil
    }

    // MARK: - Assessment

    /// Score, tier, caps, downgrades and reasons for one metric of one clip (steps 1–4 above).
    /// A metric the clip's view cannot see is `notReported` with `.viewCannotSeeMetric`, whatever the evidence.
    public func assess(_ metric: MetricID, evidence: MetricEvidence, conditions: MeasurementConditions) -> ConfidenceAssessment {
        if let view = metric.view, view != conditions.view {
            return .notReported([.viewCannotSeeMetric])
        }
        let rules = bands.confidenceRules(for: metric)
        let terms = components(for: metric, evidence: evidence, conditions: conditions)
        let score = terms.score
        let uncapped = ConfidenceTier(score: score)
        var reasons = ReasonList()
        collectWeakTermReasons(terms, conditions: conditions, into: &reasons)

        let best = rules.bestAchievableTier
        var tier = min(uncapped, best)
        var withheld = uncapped == .notReported

        // Ceilings.
        func cap(_ ceiling: ConfidenceTier?, _ reason: ConfidenceReason?) {
            guard let ceiling else { return }
            tier = min(tier, ceiling)
            if ceiling == .notReported { withheld = true }
            if ceiling < best, let reason { reasons.add(reason) }
        }
        cap(rules.ceiling(for: conditions.fpsTier), evidence.frameRateReason)
        cap(rules.ceiling(for: conditions.environment), nil)
        if !conditions.footModelAvailable { cap(rules.withoutFootModel, .noFootModel) }
        if conditions.isImported { cap(configuration.importedClipCeiling, .importedClip) }
        if evidence.stepsOverride == nil, evidence.validSteps < bands.requiredSteps(for: metric) {
            cap(configuration.fewStepsCeiling, .fewSteps)
            reasons.add(.fewSteps)
        }

        // Requirements that withhold the value.
        if let required = rules.requiredHipConfidence, let hip = evidence.hipConfidence, hip < required {
            withheld = true
            reasons.add(.lowHipConfidence)
        }
        if rules.requiresBothDirections == true, !conditions.hasBothDirections {
            withheld = true
            reasons.add(.singleDirection)
        }

        // One-tier downgrades.
        var downgrades = 0
        func downgrade(_ applies: Bool, _ reason: ConfidenceReason) {
            guard applies else { return }
            downgrades += 1
            reasons.add(reason)
        }
        downgrade(rules.downgradeOnPoorPerpendicularity == true
                  && conditions.captureQuality.perpendicularity < configuration.poorPerpendicularityThreshold, .poorPerpendicularity)
        if let threshold = rules.hipConfidenceBelow, let hip = evidence.hipConfidence {
            downgrade(hip < threshold, .lowHipConfidence)
        }
        if let threshold = rules.shoulderConfidenceBelow, let shoulder = evidence.shoulderConfidence {
            downgrade(shoulder < threshold, .lowShoulderConfidence)
        }
        downgrade(rules.usesGravity == true && !conditions.hasMeasuredGravity, .gravityUnknown)
        downgrade(rules.usesScale == true && evidence.usesScale && conditions.scaleIsUncertain, .scaleUncertain)
        downgrade(rules.needsStandingCalibration == true && !evidence.hasStandingReference, .noStandingCalibration)

        if withheld || tier == .notReported {
            if reasons.isEmpty { reasons.add(Self.weakestTermReason(terms, quality: conditions.captureQuality)) }
            for reason in evidence.additionalReasons { reasons.add(reason) }
            return ConfidenceAssessment(tier: .notReported, uncappedTier: uncapped, score: score, components: terms, reasons: reasons.values)
        }
        for _ in 0..<downgrades { tier = Self.loweredOneTier(tier) }
        for reason in evidence.additionalReasons { reasons.add(reason) }
        return ConfidenceAssessment(tier: tier, uncappedTier: uncapped, score: score, components: terms, reasons: reasons.values)
    }

    /// One tier down, never below `low`: a downgrade makes a value less trusted, it does not hide it.
    static func loweredOneTier(_ tier: ConfidenceTier) -> ConfidenceTier {
        switch tier {
        case .high: .medium
        case .medium, .low: .low
        case .notReported: .notReported
        }
    }

    // MARK: - Reasons

    private func collectWeakTermReasons(_ terms: ConfidenceComponents, conditions: MeasurementConditions, into reasons: inout ReasonList) {
        let weak = configuration.weakTermThreshold
        if terms.keypoints < weak { reasons.add(.lowKeypointConfidence) }
        if terms.steps < 1 { reasons.add(.fewSteps) }
        if terms.consistency < weak { reasons.add(.highStepVariability) }
        let quality = conditions.captureQuality
        if quality.perpendicularity < weak { reasons.add(.poorPerpendicularity) }
        if quality.frameRate < weak { reasons.add(.lowFps) }
        if quality.runnerSize < weak { reasons.add(.runnerTooSmall) }
        if quality.steadiness < weak { reasons.add(.unsteadyCamera) }
    }

    /// The reason for the smallest term, used when the score alone withholds a value and no term is below the
    /// "weak" threshold by itself. For the capture term it is the reason of its smallest sub-term.
    static func weakestTermReason(_ terms: ConfidenceComponents, quality: CaptureQuality) -> ConfidenceReason {
        let captureParts: [(Double, ConfidenceReason)] = [
            (quality.perpendicularity, .poorPerpendicularity), (quality.frameRate, .lowFps),
            (quality.runnerSize, .runnerTooSmall), (quality.steadiness, .unsteadyCamera),
        ]
        let captureReason: ConfidenceReason = captureParts.min { $0.0 < $1.0 }?.1 ?? .poorPerpendicularity
        let ranked: [(Double, ConfidenceReason)] = [
            (terms.keypoints, .lowKeypointConfidence), (terms.steps, .fewSteps),
            (terms.consistency, .highStepVariability), (terms.capture, captureReason),
        ]
        return ranked.min { $0.0 < $1.0 }?.1 ?? .lowKeypointConfidence
    }

    private func clamp(_ value: Double) -> Double {
        value.isFinite ? min(1, max(0, value)) : 0
    }
}

/// Reasons in first-seen order, without repeats.
struct ReasonList: Sendable, Equatable {
    private(set) var values: [ConfidenceReason] = []

    var isEmpty: Bool { values.isEmpty }

    mutating func add(_ reason: ConfidenceReason) {
        if !values.contains(reason) { values.append(reason) }
    }

    mutating func add(contentsOf reasons: [ConfidenceReason]) {
        for reason in reasons { add(reason) }
    }
}
