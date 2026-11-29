import Core
import Foundation

/// How per-step values are condensed into the reported number (and what the bootstrap resamples).
enum SummaryStatistic: Sendable, Equatable {
    /// "Median of near-side steps" — the default.
    case median
    /// Arithmetic mean (step length = speed × mean step time).
    case mean
    /// Harmonic mean (cadence = steps ÷ time = the harmonic mean of the per-step cadences).
    case harmonicMean

    func value(of samples: [Double]) -> Double? {
        switch self {
        case .median:
            return Stats.median(samples)
        case .mean:
            return Stats.mean(samples)
        case .harmonicMean:
            guard !samples.isEmpty, samples.allSatisfy({ $0.isFinite && $0 > 0 }) else { return nil }
            let reciprocalMean = samples.reduce(0) { $0 + 1 / $1 } / Double(samples.count)
            return reciprocalMean > 0 ? 1 / reciprocalMean : nil
        }
    }
}

/// What a calculator hands to the engine for one reported quantity: numbers and observations only. Confidence,
/// bands, status and intervals are added by the engine, the same way for every metric.
struct RawMeasurement: Sendable {
    var metric: MetricID
    /// Per-step values in the canonical unit (may be empty for quantities that are not step-based).
    var samples: [Double] = []
    var statistic: SummaryStatistic = .median
    /// Set when the value is not a statistic of `samples` (speed).
    var explicitValue: Double?
    /// S2: the same distance in centimetres.
    var secondaryValue: Double?
    var validStepCount: Int = 0
    /// Mean keypoint confidence of the joints used, in the critical frames — term (a).
    var keypointConfidence: Double = 0
    var hipConfidence: Double?
    var shoulderConfidence: Double?
    var variabilityScale: Double?
    var consistencyOverride: Double?
    var stepsOverride: Double?
    var usesScale: Bool = true
    var hasStandingReference: Bool = true
    var frameRateReason: ConfidenceReason = .lowFps
    /// Reasons that inform without changing the tier.
    var additionalReasons: [ConfidenceReason] = []
    /// Annotations that do not depend on a threshold (`.ankleFallback`, `.estimatePlusMinus`).
    var annotations: [MetricAnnotation] = []
    /// Report no bootstrap interval even with enough steps (an estimate carries its own "±").
    var suppressesInterval = false
    /// Quantities this one is computed from; its tier can never exceed theirs.
    var dependencies: [MetricID] = []
    /// Non-nil: the quantity could not be computed at all, for these reasons.
    var unavailableReasons: [ConfidenceReason]?

    init(metric: MetricID) {
        self.metric = metric
    }

    static func unavailable(_ metric: MetricID, reasons: [ConfidenceReason], validStepCount: Int = 0) -> RawMeasurement {
        var measurement = RawMeasurement(metric: metric)
        measurement.unavailableReasons = reasons
        measurement.validStepCount = validStepCount
        return measurement
    }

    /// The reported number: `explicitValue`, else the statistic of the samples.
    var value: Double? {
        if let explicitValue { return explicitValue.isFinite ? explicitValue : nil }
        return statistic.value(of: samples)
    }

    var evidence: MetricEvidence {
        MetricEvidence(keypointConfidence: keypointConfidence, validSteps: validStepCount, stepValues: samples,
                       variabilityScale: variabilityScale, consistencyOverride: consistencyOverride, stepsOverride: stepsOverride,
                       hipConfidence: hipConfidence, shoulderConfidence: shoulderConfidence, usesScale: usesScale,
                       hasStandingReference: hasStandingReference, frameRateReason: frameRateReason,
                       additionalReasons: additionalReasons)
    }
}

/// One catalog row of spec §4.2 / §4.3. Adding a metric means adding one type that conforms and listing it in
/// `MetricCalculatorRegistry.all`; confidence, bands, status, intervals and view gating come from the engine.
protocol MetricCalculator: Sendable {
    /// The quantities this row reports, e.g. `[.verticalOscillation, .verticalRatio]`.
    var metrics: [MetricID] { get }
    /// One measurement per entry of `metrics` (a missing one is reported as not measured).
    func measure(in context: MeasurementContext) -> [RawMeasurement]
}

enum MetricCalculatorRegistry {
    /// MVP rows. The v1.1 rows (S10, S12, S13, R1–R4) plug in here, one type each; their data rows already
    /// exist in bands.json and their flags gate them in `MetricsEngine`.
    static let all: [any MetricCalculator] = [
        CadenceCalculator(),
        FootLandingDistanceCalculator(),
        ShankAngleCalculator(),
        KneeFlexionAtContactCalculator(),
        PeakStanceKneeFlexionCalculator(),
        TrunkLeanCalculator(),
        VerticalOscillationCalculator(),
        GroundContactCalculator(),
        FootStrikeCalculator(),
        SpeedCalculator(),
    ]
}
