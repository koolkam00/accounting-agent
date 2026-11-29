import Core
import Foundation

/// One row of `bands.json`: everything the spec's metric tables say about one reported quantity.
public struct MetricBandEntry: Codable, Sendable, Equatable {
    /// Population band; `nil` for descriptive metrics.
    public var band: BandDefinition?
    /// One or two evidence grades, e.g. `[.b, .c]` for a "B/C" row. Empty for purely descriptive rows.
    public var grades: [EvidenceGrade]
    /// How the status is decided: against the band, always typical (S9), or never judged.
    public var statusPolicy: StatusPolicy
    /// Flags beyond a threshold (S2 > 30 %LL, S3 > 12°, S4 < 8°, …).
    public var annotations: [AnnotationRule]?
    /// Statuses forced by a threshold (S6 backward → watch).
    public var statusOverrides: [StatusOverride]?
    /// MDC prior ("smallest real change"); `nil` when the spec gives none.
    public var minimumDetectableChange: MinimumDetectableChangePrior?
    /// Valid steps needed for full weight in confidence term (b): S1 6, angle metrics 4.
    public var requiredSteps: Int
    /// The row's "Confidence rules" column; `nil` = no ceiling and no downgrade.
    public var confidence: ConfidenceRules?
    /// S9 only.
    public var footStrike: FootStrikeThresholds?
    /// S8 only: frame-rate tiers at which the value is an estimate, with its "±" in the metric's unit
    /// (`{"fps60": 17}` → "Estimate ±17 ms"). Keys are `FPSTier` raw values.
    public var estimatePlusMinusByFrameRate: [String: Double]?

    public init(band: BandDefinition? = nil, grades: [EvidenceGrade], statusPolicy: StatusPolicy,
                annotations: [AnnotationRule]? = nil, statusOverrides: [StatusOverride]? = nil,
                minimumDetectableChange: MinimumDetectableChangePrior? = nil, requiredSteps: Int,
                confidence: ConfidenceRules? = nil, footStrike: FootStrikeThresholds? = nil,
                estimatePlusMinusByFrameRate: [String: Double]? = nil) {
        self.band = band
        self.grades = grades
        self.statusPolicy = statusPolicy
        self.annotations = annotations
        self.statusOverrides = statusOverrides
        self.minimumDetectableChange = minimumDetectableChange
        self.requiredSteps = requiredSteps
        self.confidence = confidence
        self.footStrike = footStrike
        self.estimatePlusMinusByFrameRate = estimatePlusMinusByFrameRate
    }

    /// Checks one row. Throws the first problem found.
    func validate(as metric: MetricID) throws {
        if case .fixed(let lower, let upper) = band {
            guard lower.isFinite, upper.isFinite else { throw BandsCatalogError.nonFiniteNumber(metric.rawValue) }
            guard lower < upper else { throw BandsCatalogError.invertedBand(metric.rawValue) }
        }
        if statusPolicy == .band || statusPolicy == .watchOnly, band == nil {
            throw BandsCatalogError.missingBand(metric)
        }
        let minimumGrades = band == nil ? 0 : 1
        guard grades.count >= minimumGrades, grades.count <= 2, Set(grades).count == grades.count else {
            throw BandsCatalogError.invalidGrades(metric)
        }
        guard requiredSteps >= 1 else { throw BandsCatalogError.invalidRequiredSteps(metric) }

        if let prior = minimumDetectableChange {
            var values: [Double] = []
            if let all = prior.allFrameRates { values.append(all) }
            for (key, value) in prior.byFrameRate ?? [:] {
                guard FPSTier(rawValue: key) != nil else { throw BandsCatalogError.unknownFrameRateTier(metric, key) }
                values.append(value)
            }
            guard !values.isEmpty, values.allSatisfy({ $0.isFinite && $0 > 0 }) else {
                throw BandsCatalogError.invalidMinimumDetectableChange(metric)
            }
        }
        for (key, value) in estimatePlusMinusByFrameRate ?? [:] {
            guard FPSTier(rawValue: key) != nil else { throw BandsCatalogError.unknownFrameRateTier(metric, key) }
            guard value.isFinite, value > 0 else { throw BandsCatalogError.invalidThreshold(metric) }
        }
        for rule in annotations ?? [] where !rule.threshold.isFinite {
            throw BandsCatalogError.nonFiniteNumber(metric.rawValue)
        }
        for rule in statusOverrides ?? [] where !rule.threshold.isFinite {
            throw BandsCatalogError.nonFiniteNumber(metric.rawValue)
        }
        if let footStrike {
            guard footStrike.rearfootAbove.isFinite, footStrike.forefootBelow.isFinite,
                  footStrike.forefootBelow < footStrike.rearfootAbove else { throw BandsCatalogError.invalidThreshold(metric) }
        }
        if let rules = confidence {
            for key in (rules.ceilingByFrameRate ?? [:]).keys where FPSTier(rawValue: key) == nil {
                throw BandsCatalogError.unknownFrameRateTier(metric, key)
            }
            for key in (rules.ceilingByEnvironment ?? [:]).keys where CaptureEnvironment(rawValue: key) == nil {
                throw BandsCatalogError.unknownEnvironment(metric, key)
            }
            let thresholds = [rules.hipConfidenceBelow, rules.shoulderConfidenceBelow, rules.requiredHipConfidence].compactMap { $0 }
            guard thresholds.allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= 1 }) else { throw BandsCatalogError.invalidThreshold(metric) }
        }
    }
}
