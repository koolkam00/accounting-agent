import Core
import Foundation

/// Turns a tracked, segmented clip into the reported metrics (spec §4.1, §4.2, §4.7).
///
/// For every catalog row the matching calculator measures per-step values; the engine then does the same four
/// things for every quantity: summary (median, IQR, seeded bootstrap interval), confidence (`ConfidenceModel`),
/// band (population, or the runner's own once a personal baseline exists) and status (`BandClassifier`).
///
/// Hard rules enforced here rather than in the calculators:
/// - **View gating.** A side clip never yields rear-view metrics and a rear clip never yields side-view metrics:
///   a metric whose view differs from the clip's is `notReported` with `.viewCannotSeeMetric`, without its
///   calculator being run.
/// - **Feature flags.** A metric whose flag is off is not computed and not listed.
/// - A value with `notReported` confidence carries no number; a low-confidence value keeps its number but gets
///   no status, no threshold flags, and can never be a Focus.
public struct MetricsEngine: Sendable {
    /// Bump when a change here can alter a reported number. Recorded in `AnalysisVersion.metrics`.
    public static let algorithmVersion = 1

    /// Tunables that are not part of bands.json.
    public struct Settings: Sendable, Equatable {
        /// Spec §4.6.4: a step whose critical-frame keypoint confidence is below this is not used.
        public var minimumCriticalConfidence: Double
        /// Contract B6: a bootstrap interval is only reported with at least this many valid steps.
        public var minimumStepsForInterval: Int
        /// Resamples per bootstrap interval.
        public var bootstrapResamples: Int
        /// Seed of the bootstrap generator (mixed with the metric's key), so intervals are reproducible.
        public var bootstrapSeed: UInt64
        /// Apply the angle low-pass to the hip-height curve of S7.
        public var lowPassesHipHeight: Bool
        /// How angles read at initial contact (S3, S4, S9) are smoothed on top of the 1-€ filter.
        public var contactAngleSmoothing: ContactAngleSmoothing

        public init(minimumCriticalConfidence: Double = 0.3, minimumStepsForInterval: Int = 5, bootstrapResamples: Int = 1000,
                    bootstrapSeed: UInt64 = 0x466F_726D_6C69_6E65, lowPassesHipHeight: Bool = true,
                    contactAngleSmoothing: ContactAngleSmoothing = .eventWindow) {
            self.minimumCriticalConfidence = minimumCriticalConfidence
            self.minimumStepsForInterval = minimumStepsForInterval
            self.bootstrapResamples = bootstrapResamples
            self.bootstrapSeed = bootstrapSeed
            self.lowPassesHipHeight = lowPassesHipHeight
            self.contactAngleSmoothing = contactAngleSmoothing
        }
    }

    /// The two ways an angle AT initial contact can be smoothed.
    public enum ContactAngleSmoothing: Sendable, Equatable, CaseIterable {
        /// A small Savitzky–Golay window around the event (the default; spec §4.6.1 treats events this way).
        case eventWindow
        /// The same 8 Hz zero-phase Butterworth low-pass as the stance-phase curves. Reads knee flexion at contact
        /// up to 3.6–4.6° high on the synthetic runner; kept so the choice can be re-examined on real footage.
        case lowPass
    }

    public let bands: BandsCatalog
    public let settings: Settings
    let calculators: [any MetricCalculator]
    let confidenceModel: ConfidenceModel
    let classifier = BandClassifier()

    /// The engine with every MVP calculator and default settings.
    public init(bands: BandsCatalog) {
        self.init(bands: bands, settings: Settings(), calculators: MetricCalculatorRegistry.all)
    }

    /// The engine with every MVP calculator and the given settings.
    public init(bands: BandsCatalog, settings: Settings) {
        self.init(bands: bands, settings: settings, calculators: MetricCalculatorRegistry.all)
    }

    init(bands: BandsCatalog, settings: Settings = Settings(), calculators: [any MetricCalculator],
         confidence: ConfidenceModel.Configuration = ConfidenceModel.Configuration()) {
        self.bands = bands
        self.settings = settings
        self.calculators = calculators
        confidenceModel = ConfidenceModel(bands: bands, configuration: confidence)
    }

    /// Every metric this engine knows, in catalog order. One entry per quantity whose feature flag is on.
    public func compute(_ input: MetricsInput) -> [MetricValue] {
        let context = MeasurementContext(input: input, catalog: bands, settings: settings)
        var drafts: [MetricID: MetricDraft] = [:]
        for calculator in calculators {
            let wanted = calculator.metrics.filter { input.flags.allows($0) }
            guard !wanted.isEmpty else { continue }
            let visible = wanted.filter { $0.view == nil || $0.view == input.capture.view }
            for metric in wanted where !visible.contains(metric) {
                drafts[metric] = MetricDraft(metric: metric, unavailable: [.viewCannotSeeMetric])
            }
            guard !visible.isEmpty else { continue }
            let measurements = calculator.measure(in: context)
            for metric in visible {
                if let measurement = measurements.first(where: { $0.metric == metric }) {
                    drafts[metric] = draft(from: measurement, context: context)
                } else {
                    drafts[metric] = MetricDraft(metric: metric, unavailable: [.fewSteps])
                }
            }
        }
        resolveDependencies(&drafts)
        return MetricID.allCases.compactMap { metric in
            drafts[metric].map { finish($0, context: context, baseline: input.baseline) }
        }
    }

    // MARK: - Steps

    /// Summary statistics and confidence for one measurement.
    private func draft(from measurement: RawMeasurement, context: MeasurementContext) -> MetricDraft {
        if let reasons = measurement.unavailableReasons {
            return MetricDraft(metric: measurement.metric, unavailable: reasons, validStepCount: measurement.validStepCount)
        }
        guard let value = measurement.value else {
            return MetricDraft(metric: measurement.metric, unavailable: [.fewSteps], validStepCount: measurement.validStepCount)
        }
        var draft = MetricDraft(metric: measurement.metric)
        draft.value = value
        draft.secondaryValue = measurement.secondaryValue
        draft.validStepCount = measurement.validStepCount
        draft.annotations = measurement.annotations
        draft.dependencies = measurement.dependencies
        draft.iqr = measurement.samples.count >= 2 ? Stats.iqr(measurement.samples) : nil
        if !measurement.suppressesInterval, measurement.samples.count >= settings.minimumStepsForInterval {
            var generator = SeededGenerator(seed: settings.bootstrapSeed ^ Self.stableHash(measurement.metric.rawValue))
            let statistic = measurement.statistic
            draft.interval95 = Stats.bootstrapCI(measurement.samples, statistic: { statistic.value(of: $0) },
                                                 resamples: settings.bootstrapResamples, level: 0.95, using: &generator)
        }
        draft.confidence = confidenceModel.assess(measurement.metric, evidence: measurement.evidence, conditions: context.conditions)
        return draft
    }

    /// A derived quantity is never more trusted than what it was computed from.
    private func resolveDependencies(_ drafts: inout [MetricID: MetricDraft]) {
        // Chains are at most two long (ratio → step length → speed); three sweeps settle them in any order.
        for _ in 0..<3 {
            for metric in MetricID.allCases {
                guard var draft = drafts[metric], !draft.dependencies.isEmpty, draft.confidence.tier != .notReported else { continue }
                var tier = draft.confidence.tier
                var reasons = ReasonList()
                reasons.add(contentsOf: draft.confidence.reasons)
                for dependency in draft.dependencies {
                    let source = drafts[dependency]?.confidence ?? .notReported([.fewSteps])
                    if source.tier < tier {
                        tier = source.tier
                        reasons.add(contentsOf: source.reasons)
                    }
                }
                guard tier != draft.confidence.tier else { continue }
                draft.confidence.tier = tier
                draft.confidence.reasons = reasons.values
                drafts[metric] = draft
            }
        }
    }

    /// Band, status, threshold flags; and the Core invariants for `notReported` and low confidence.
    private func finish(_ draft: MetricDraft, context: MeasurementContext, baseline: PersonalBaseline?) -> MetricValue {
        let metric = draft.metric
        var confidence = draft.confidence
        guard let value = draft.value, confidence.tier != .notReported else {
            return MetricValue(metric: metric, value: nil, validStepCount: draft.validStepCount,
                               confidence: ConfidenceAssessment(tier: .notReported, uncappedTier: confidence.uncappedTier,
                                                                score: confidence.score, components: confidence.components,
                                                                reasons: confidence.reasons))
        }
        let speed = context.speed.metersPerSecond
        let policy = bands.statusPolicy(for: metric)
        var annotations = draft.annotations
        var band = bands.populationBand(for: metric, speed: speed)
        if band != nil, bands.usesDefaultSpeedRow(for: metric, speed: speed) {
            // Spec §4: "If speed is unknown, use the 3.3 m/s row and add the speedUnknown reason."
            annotations.append(.defaultSpeedBand)
            if !confidence.reasons.contains(.speedUnknown) { confidence.reasons.append(.speedUnknown) }
        }
        if let population = band, policy == .band, let personal = baseline?.band(for: metric) {
            band = AppliedBand(primary: personal, source: .personal, secondary: population.primary, grades: population.grades)
        }
        let judgement = classifier.judge(value: value, band: band?.primary, confidence: confidence.tier, policy: policy,
                                         overrides: bands.statusOverrides(for: metric))
        if confidence.tier >= .medium {
            for rule in bands.annotationRules(for: metric) where rule.when.matches(value, threshold: rule.threshold) {
                annotations.append(rule.annotation.annotation)
            }
            if metric == .footStrikeAngle, let thresholds = bands.footStrikeThresholds {
                annotations.append(.footStrike(thresholds.pattern(forStrikeAngle: value)))
            }
        }
        return MetricValue(metric: metric, value: value, secondaryValue: draft.secondaryValue, interval95: draft.interval95,
                           iqr: draft.iqr, validStepCount: draft.validStepCount, confidence: confidence, band: band,
                           status: judgement.status, distanceOutside: judgement.distanceOutside, annotations: annotations)
    }

    /// FNV-1a, so the bootstrap seed of a metric is the same on every platform and run.
    static func stableHash(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return hash
    }
}

/// A metric on its way from measurement to `MetricValue`.
struct MetricDraft: Sendable {
    var metric: MetricID
    var value: Double?
    var secondaryValue: Double?
    var interval95: ValueInterval?
    var iqr: Double?
    var validStepCount = 0
    var confidence: ConfidenceAssessment = .notReported([])
    var annotations: [MetricAnnotation] = []
    var dependencies: [MetricID] = []

    init(metric: MetricID) {
        self.metric = metric
    }

    init(metric: MetricID, unavailable reasons: [ConfidenceReason], validStepCount: Int = 0) {
        self.metric = metric
        self.validStepCount = validStepCount
        confidence = .notReported(reasons)
    }
}
