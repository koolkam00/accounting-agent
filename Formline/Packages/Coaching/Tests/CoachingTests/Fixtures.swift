import Core
import Foundation
import FormlineResources
@testable import Coaching

/// Hand-built inputs. Everything is fixed: no clock, no randomness.
enum Fixture {
    /// 2026-06-01 09:00:00 UTC.
    static let date = Date(timeIntervalSince1970: 1_780_304_400)

    static let allFlagsOn = FeatureFlags(overrides: Dictionary(uniqueKeysWithValues: FeatureFlag.allCases.map { ($0, true) }))
    /// Every v1.1 metric on, but the 60-drill library off.
    static let metricFlagsOnLibraryOff = allFlagsOn.setting(.extendedDrillLibrary, to: false)

    static func library() throws -> DrillLibrary {
        try DrillLibrary.decode(FormlineResources.data(for: .drills))
    }

    /// A plausible reference band per metric (canonical units). Only used to build believable values.
    static func band(for metric: MetricID) -> ValueInterval {
        switch metric {
        case .cadence: ValueInterval(lower: 162, upper: 180)
        case .footLandingDistance: ValueInterval(lower: 10, upper: 25)
        case .shankAngleAtIC: ValueInterval(lower: 0, upper: 8)
        case .kneeFlexionAtIC: ValueInterval(lower: 10, upper: 25)
        case .peakStanceKneeFlexion: ValueInterval(lower: 35, upper: 50)
        case .trunkLean: ValueInterval(lower: 3, upper: 12)
        case .verticalOscillation: ValueInterval(lower: 6, upper: 10)
        case .verticalRatio: ValueInterval(lower: 6, upper: 10)
        case .groundContactTime: ValueInterval(lower: 225, upper: 275)
        case .dutyFactor: ValueInterval(lower: 30, upper: 40)
        case .hipExtensionAtTO: ValueInterval(lower: 10, upper: 25)
        case .elbowRange: ValueInterval(lower: 20, upper: 60)
        case .pelvicDropLeft, .pelvicDropRight: ValueInterval(lower: 2, upper: 6)
        case .stepWidth: ValueInterval(lower: 4, upper: 12)
        default: ValueInterval(lower: -10, upper: 10)
        }
    }

    /// A value 40 % of the band width outside the band, on the side the target names.
    static func value(outside target: FocusTarget) -> Double {
        let band = band(for: target.metric)
        return target.direction == .aboveBand ? band.upper + 0.4 * band.width : band.lower - 0.4 * band.width
    }

    static func capture(view: CameraView = .side, environment: CaptureEnvironment = .treadmill, fps: Double = 240) -> CaptureMetadata {
        CaptureMetadata(
            id: UUID(uuidString: "00000000-0000-0000-0000-0000000000C1") ?? UUID(),
            capturedAt: date, view: view, environment: environment, nominalFPS: fps,
            resolution: PixelSize(width: 1920, height: 1080), durationSeconds: 10,
            treadmillBeltSpeedMetersPerSecond: environment == .treadmill ? 3.3 : nil,
            quality: CaptureQuality(perpendicularity: 0.95, frameRate: 1, runnerSize: 0.9, steadiness: 0.95),
            fingerprint: CaptureFingerprint(view: view, environment: environment, fpsTier: FPSTier(fps: fps), nearSide: view == .side ? .left : nil))
    }

    static func metric(_ metric: MetricID, _ value: Double?, tier: ConfidenceTier = .high, status: BandStatus = .typical,
                       bandSource: BandSource = .population, distanceOutside: Double = 0,
                       reasons: [ConfidenceReason] = [], annotations: [MetricAnnotation] = []) -> MetricValue {
        guard let value, tier != .notReported else { return .notReported(metric, reasons: reasons) }
        return MetricValue(
            metric: metric, value: value, validStepCount: 12,
            confidence: ConfidenceAssessment(tier: tier, score: tier == .high ? 0.85 : 0.6, reasons: reasons),
            band: AppliedBand(primary: band(for: metric), source: bandSource, grades: [.b, .c]),
            status: tier >= .medium ? status : .notMeasured, distanceOutside: distanceOutside, annotations: annotations)
    }

    /// In-band values for the MVP side metrics.
    static func typicalSideMetrics(tier: ConfidenceTier = .high) -> [MetricValue] {
        [
            metric(.cadence, 172, tier: tier), metric(.footLandingDistance, 18, tier: tier), metric(.shankAngleAtIC, 4, tier: tier),
            metric(.kneeFlexionAtIC, 16, tier: tier), metric(.peakStanceKneeFlexion, 42, tier: tier), metric(.trunkLean, 7, tier: tier),
            metric(.verticalOscillation, 8.1, tier: tier), metric(.verticalRatio, 7.4, tier: tier),
            metric(.groundContactTime, 240, tier: tier), metric(.dutyFactor, 34, tier: tier),
            metric(.speed, 3.3, tier: tier), metric(.stepLength, 115, tier: tier),
        ]
    }

    static func analysis(metrics: [MetricValue], focus: FocusSelection, warnings: [AnalysisWarning] = [],
                         view: CameraView = .side, environment: CaptureEnvironment = .treadmill) -> SessionAnalysis {
        SessionAnalysis(
            id: UUID(uuidString: "00000000-0000-0000-0000-0000000000A1") ?? UUID(),
            createdAt: date, capture: capture(view: view, environment: environment),
            version: AnalysisVersion(pipeline: 1, gait: 1, metrics: 1, bands: 1, poseModel: "vision-body-2d"),
            gait: GaitAnalysis(events: [], steps: [], passes: [RunPass(index: 0, firstFrameIndex: 0, lastFrameIndex: 100, direction: .leftToRight, nearSide: view == .side ? .left : nil)]),
            metrics: metrics, focus: focus, warnings: warnings)
    }

    static func focusItem(_ target: FocusTarget, score: Double = 1) -> FocusItem {
        FocusItem(metric: target.metric, direction: target.direction, distanceOutside: 0.4, score: score)
    }

    /// A session whose Focus is exactly `targets` (at most two), with matching out-of-band values.
    static func analysis(focusedOn targets: [FocusTarget], tier: ConfidenceTier = .high, bandSource: BandSource = .population,
                         warnings: [AnalysisWarning] = [], reasons: [ConfidenceReason] = []) -> SessionAnalysis {
        var metrics = typicalSideMetrics().filter { value in !targets.contains { $0.metric == value.metric } }
        for target in targets {
            metrics.append(metric(target.metric, value(outside: target), tier: tier, status: .outside, bandSource: bandSource,
                                  distanceOutside: 0.4, reasons: reasons))
        }
        let view: CameraView = targets.first?.metric.view ?? .side
        return analysis(metrics: metrics, focus: FocusSelection(state: .priorities, items: targets.map { focusItem($0) }),
                        warnings: warnings, view: view)
    }

    static func nothingStandsOut(warnings: [AnalysisWarning] = []) -> SessionAnalysis {
        analysis(metrics: typicalSideMetrics(), focus: FocusSelection(state: .nothingStandsOut), warnings: warnings)
    }

    static func notEnoughConfidence(reasons: [ConfidenceReason] = [.poorPerpendicularity, .fewSteps], warnings: [AnalysisWarning] = []) -> SessionAnalysis {
        let metrics = MetricID.mvpSideMetrics.map { id in
            id == .cadence ? metric(id, 170, tier: .low, reasons: reasons) : MetricValue.notReported(id, reasons: reasons)
        }
        return analysis(metrics: metrics, focus: FocusSelection(state: .notEnoughConfidence), warnings: warnings)
    }

    /// Every pair of distinct-metric MVP targets would be 380 plans; this fixed sample keeps tests quick
    /// while still mixing categories and directions.
    static var targetPairs: [[FocusTarget]] {
        let targets = FocusCatalog.mvpSideTargets
        return targets.indices.map { index in [targets[index], targets[(index + 7) % targets.count]] }
            .filter { $0[0].metric != $0[1].metric }
    }

    static func comparison(_ metrics: [MetricComparison], blockers: [ComparabilityIssue] = [], cautions: [ComparabilityIssue] = []) -> SessionComparison {
        SessionComparison(
            beforeSessionID: UUID(uuidString: "00000000-0000-0000-0000-0000000000B1") ?? UUID(),
            afterSessionID: UUID(uuidString: "00000000-0000-0000-0000-0000000000B2") ?? UUID(),
            comparability: ComparabilityAssessment(blockers: blockers, cautions: cautions), metrics: metrics)
    }

    static func change(_ metric: MetricID, before: Double, after: Double, mdc: Double, verdict: ComparisonVerdict?) -> MetricComparison {
        MetricComparison(metric: metric, before: before, after: after, delta: after - before, minimumDetectableChange: mdc, verdict: verdict)
    }
}

/// Text checks shared by the lint tests.
enum Lint {
    /// `CopySafety` plus the coaching rules.
    static func problems(in strings: [String]) -> [String] {
        Set(strings).sorted().flatMap { string in CoachingCopyLint.violations(in: string).map { "\($0): \(string)" } }
    }

    static func count(of pattern: String, in text: String) -> Int {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return -1 }
        return regex.numberOfMatches(in: text, options: [], range: NSRange(text.startIndex..<text.endIndex, in: text))
    }

    /// A 0–100 style score in any of its usual spellings.
    static let scorePatterns = [
        #"\bscor(e|es|ed|ing)\b"#, #"\d\s*/\s*100\b"#, #"\bout of (100|a hundred)\b"#, #"\b\d{1,3}\s+points?\b"#,
        #"\brating\b"#, #"\bgrade[sd]?\b"#, #"\b\d{1,3}\s*%\s*(form|overall)\b"#,
    ]

    static func looksLikeScore(_ text: String) -> Bool {
        scorePatterns.contains { count(of: $0, in: text) > 0 }
    }
}
