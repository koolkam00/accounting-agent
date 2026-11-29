import Core
import Foundation

extension Samples {
    /// The spec's seed bands at 3.3 m/s (§4 speed table and §4.2), for building self-consistent sample values.
    /// The real bands live in `bands.json` and are applied by MetricsKit; this copy only keeps samples plausible.
    public static func referenceBand(for metric: MetricID) -> AppliedBand? {
        func band(_ lower: Double, _ upper: Double, _ grades: [EvidenceGrade]) -> AppliedBand {
            AppliedBand(primary: ValueInterval(lower: lower, upper: upper), source: .population, grades: grades)
        }
        switch metric {
        case .cadence: return band(162, 180, [.c])
        case .footLandingDistance: return band(10, 25, [.b, .c])
        case .shankAngleAtIC: return band(0, 8, [.b, .c])
        case .kneeFlexionAtIC: return band(10, 25, [.b, .c])
        case .peakStanceKneeFlexion: return band(35, 50, [.b])
        case .trunkLean: return band(3, 12, [.b])
        case .verticalOscillation, .verticalRatio: return band(6, 10, [.c])
        case .groundContactTime: return band(225, 275, [.c])
        default: return nil
        }
    }

    /// A typical value for a metric at 3.3 m/s, in its canonical unit (inside `referenceBand` where one exists).
    public static func typicalValue(for metric: MetricID) -> Double {
        switch metric {
        case .cadence, .watchCadence: 171
        case .footLandingDistance: 16
        case .shankAngleAtIC: 5
        case .kneeFlexionAtIC: 16
        case .peakStanceKneeFlexion: 43
        case .trunkLean: 7
        case .verticalOscillation, .watchVerticalOscillation: 8
        case .verticalRatio: 6.9
        case .groundContactTime, .watchGroundContactTime: 250
        case .dutyFactor: 35.5
        case .footStrikeAngle: 14
        case .hipExtensionAtTO: 15
        case .speed, .watchSpeed: 3.3
        case .stepLength: 116
        case .watchStrideLength: 232
        case .neckFlexion: 10
        case .elbowRange: 30
        case .symmetryFootLanding, .symmetryKneeFlexionAtIC, .symmetryGroundContactTime: 2
        case .pelvicDropLeft, .pelvicDropRight: 4
        case .kneeFrontalAngleLeft, .kneeFrontalAngleRight: 176
        case .stepWidth: 6
        case .armCrossover: 20
        case .watchPower: 260
        case .watchHeartRate: 152
        }
    }

    /// §4.1 status rule: inside the band → typical; outside by ≤ 25 % of the band width → watch; beyond → outside.
    /// Returns the status with `distanceOutside = max(0, |value − nearest edge|) / bandWidth`.
    /// A value that is not a finite number cannot be judged: `.notMeasured`, distance 0.
    public static func bandStatus(value: Double, in band: ValueInterval) -> (status: BandStatus, distanceOutside: Double) {
        guard value.isFinite else { return (.notMeasured, 0) }
        if band.contains(value) { return (.typical, 0) }
        guard band.width > 0 else { return (.outside, 0) }
        let distance = (value < band.lower ? band.lower - value : value - band.upper) / band.width
        return (distance <= 0.25 ? .watch : .outside, distance)
    }

    /// An assessment whose score sits inside the tier (0.85 / 0.6 / 0.4; `notReported` has score 0 and no components).
    public static func confidence(_ tier: ConfidenceTier = .high, reasons: [ConfidenceReason] = []) -> ConfidenceAssessment {
        let score: Double
        switch tier {
        case .high: score = 0.85
        case .medium: score = 0.6
        case .low: score = 0.4
        case .notReported: score = 0
        }
        guard tier != .notReported else { return .notReported(reasons) }
        return ConfidenceAssessment(tier: tier, score: score,
                                    components: ConfidenceComponents(keypoints: score, steps: score, capture: score, consistency: score),
                                    reasons: reasons)
    }

    /// One metric value that obeys the Core invariants:
    /// - `tier == .notReported` → no value, status `.notMeasured`;
    /// - low confidence keeps its value but gets status `.notMeasured` and distance 0;
    /// - otherwise status and `distanceOutside` follow from the band by the §4.1 rule, unless `status` is given.
    ///
    /// `value` defaults to `typicalValue(for:)`; `band` defaults to `referenceBand(for:)` (pass `.some(nil)` for none).
    /// S9 always reports `.typical` ("no pattern is correct"); S2 also carries centimetres for a 92.75 cm leg.
    public static func metricValue(_ metric: MetricID, value: Double? = nil, tier: ConfidenceTier = .high,
                                   reasons: [ConfidenceReason] = [], band: AppliedBand?? = nil, status: BandStatus? = nil,
                                   validStepCount: Int = 8, interval95HalfWidth: Double? = nil,
                                   annotations: [MetricAnnotation] = []) -> MetricValue {
        guard tier != .notReported else { return .notReported(metric, reasons: reasons) }
        let resolved = value ?? typicalValue(for: metric)
        let appliedBand: AppliedBand? = band ?? referenceBand(for: metric)
        var resolvedStatus = BandStatus.notMeasured
        var distance = 0.0
        if tier >= .medium {
            if metric == .footStrikeAngle {
                resolvedStatus = .typical
            } else if let appliedBand {
                let judged = bandStatus(value: resolved, in: appliedBand.primary)
                resolvedStatus = judged.status
                distance = judged.distanceOutside
            }
            if let status {
                resolvedStatus = status
                if status == .typical || status == .notMeasured { distance = 0 }
            }
        }
        var notes = annotations
        if metric == .footStrikeAngle, !notes.contains(where: { if case .footStrike = $0 { true } else { false } }) {
            let pattern: FootStrikePattern = resolved > 8 ? .rearfoot : (resolved < -1.6 ? .forefoot : .midfoot)
            notes.append(.footStrike(pattern))
        }
        return MetricValue(
            metric: metric, value: resolved,
            secondaryValue: metric == .footLandingDistance ? resolved * 92.75 / 100 : nil,
            interval95: interval95HalfWidth.map { ValueInterval(lower: resolved - $0, upper: resolved + $0) },
            iqr: interval95HalfWidth.map { $0 * 0.7 },
            validStepCount: validStepCount, confidence: confidence(tier, reasons: reasons), band: appliedBand,
            status: resolvedStatus, distanceOutside: distance, annotations: notes)
    }

    /// Every MVP side-view metric (S1–S9, S11), typical for 3.3 m/s, with `overrides` replacing individual values.
    public static func typicalMetrics(tier: ConfidenceTier = .high, overrides: [MetricID: Double] = [:]) -> [MetricValue] {
        MetricID.mvpSideMetrics.map { metricValue($0, value: overrides[$0], tier: tier) }
    }

    /// A finished analysis. Defaults: a treadmill capture, a 12-step gait, every MVP side metric typical at high
    /// confidence, and "nothing stands out". Pass `focus: nil` to derive the focus state from `metrics`
    /// (`.nothingStandsOut` with ≥ 4 metrics at medium confidence or better, else `.notEnoughConfidence`).
    public static func sessionAnalysis(
        id: UUID = Samples.uuid(2),
        createdAt: Date = Samples.referenceDate,
        capture: CaptureMetadata = Samples.captureMetadata(),
        version: AnalysisVersion = Samples.analysisVersion(),
        gait: GaitAnalysis? = nil,
        metrics: [MetricValue]? = nil,
        focus: FocusSelection? = nil,
        warnings: [AnalysisWarning] = [],
        speedMetersPerSecond: Double? = 3.3
    ) -> SessionAnalysis {
        let resolvedMetrics = metrics ?? typicalMetrics()
        let resolvedGait = gait ?? gaitAnalysis(fps: capture.nominalFPS, speedMetersPerSecond: speedMetersPerSecond,
                                                nearSide: capture.fingerprint.nearSide ?? .right)
        let confident = resolvedMetrics.filter { $0.isReported && $0.confidence.tier >= .medium }.count
        let resolvedFocus = focus ?? FocusSelection(state: confident >= 4 ? .nothingStandsOut : .notEnoughConfidence)
        return SessionAnalysis(id: id, createdAt: createdAt, capture: capture, version: version, gait: resolvedGait,
                               metrics: resolvedMetrics, focus: resolvedFocus, warnings: warnings)
    }
}
