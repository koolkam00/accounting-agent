import Core
import XCTest
@testable import TestSupport

/// Sample builders: sensible defaults that obey the Core invariants.
final class SamplesTests: XCTestCase {
    func testIdentifiersAreStablePerSeed() {
        XCTAssertEqual(Samples.uuid(1), Samples.uuid(1))
        XCTAssertNotEqual(Samples.uuid(1), Samples.uuid(2))
        XCTAssertEqual(Samples.uuid(seed: 42), Samples.uuid(42))
        XCTAssertEqual(Set((0..<200).map { Samples.uuid($0) }).count, 200)
        // Formatted as a version-4, variant-1 UUID.
        let text = Array(Samples.uuid(7).uuidString)
        XCTAssertEqual(text[14], "4")
        XCTAssertTrue(["8", "9", "A", "B"].contains(text[19]))
    }

    func testCaptureMetadataDefaultsDescribeALiveSideViewTreadmillClip() {
        let capture = Samples.captureMetadata()
        XCTAssertEqual(capture.view, .side)
        XCTAssertEqual(capture.environment, .treadmill)
        XCTAssertEqual(capture.nominalFPS, 240)
        XCTAssertEqual(capture.fpsTier, .fps240)
        XCTAssertEqual(capture.treadmillBeltSpeedMetersPerSecond, 3.3)
        XCTAssertFalse(capture.isImported)
        XCTAssertTrue(capture.hasMeasuredGravity)
        XCTAssertEqual(capture.gravityDown, .imageDown)
        XCTAssertNotNil(capture.calibration)
        XCTAssertEqual(capture.quality.score, 1, accuracy: 1e-12)
        XCTAssertEqual(capture.fingerprint.view, .side)
        XCTAssertEqual(capture.fingerprint.fpsTier, .fps240)
        XCTAssertEqual(capture.fingerprint.nearSide, .right)
        XCTAssertEqual(capture.capturedAt, Samples.referenceDate)
        XCTAssertEqual(capture, Samples.captureMetadata(), "deterministic")
    }

    func testCaptureMetadataFollowsItsArguments() {
        let outdoor = Samples.captureMetadata(environment: .outdoor, fps: 60, isImported: true, nearSide: .left)
        XCTAssertNil(outdoor.treadmillBeltSpeedMetersPerSecond, "no belt outdoors")
        XCTAssertEqual(outdoor.fingerprint.environment, .outdoor)
        XCTAssertEqual(outdoor.fingerprint.fpsTier, .fps60)
        XCTAssertTrue(outdoor.fingerprint.isImported)
        XCTAssertEqual(outdoor.fingerprint.nearSide, .left)
        XCTAssertEqual(outdoor.quality.frameRate, CaptureQuality.frameRateTerm(for: .fps60))
        XCTAssertEqual(Samples.captureMetadata(treadmillBeltSpeedMetersPerSecond: 4.2).treadmillBeltSpeedMetersPerSecond, 4.2)
        XCTAssertNil(Samples.captureMetadata(view: .rear).fingerprint.nearSide, "a rear view has no near side")
        XCTAssertNil(Samples.captureMetadata(calibration: nil).calibration)
        let fingerprint = CaptureFingerprint(view: .side, environment: .outdoor, fpsTier: .fps120)
        XCTAssertEqual(Samples.captureMetadata(fingerprint: fingerprint).fingerprint, fingerprint)
    }

    /// Core invariant: a value is nil exactly when the tier is `.notReported`; low confidence gets no status.
    func testMetricValueObeysTheConfidenceInvariants() {
        for metric in MetricID.allCases {
            let high = Samples.metricValue(metric)
            XCTAssertEqual(high.metric, metric)
            XCTAssertNotNil(high.value)
            XCTAssertTrue(high.isReported)
            XCTAssertEqual(high.confidence.tier, .high)
            XCTAssertEqual(high.distanceOutside, 0, "typical defaults sit inside their band")

            let low = Samples.metricValue(metric, tier: .low)
            XCTAssertNotNil(low.value, "low-confidence values keep their value")
            XCTAssertEqual(low.status, .notMeasured, "…but never get a status chip")
            XCTAssertFalse(low.showsStatus)
            XCTAssertEqual(low.distanceOutside, 0)

            let missing = Samples.metricValue(metric, tier: .notReported, reasons: [.fewSteps])
            XCTAssertNil(missing.value)
            XCTAssertEqual(missing.confidence.tier, .notReported)
            XCTAssertEqual(missing.confidence.reasons, [.fewSteps])
            XCTAssertEqual(missing.status, .notMeasured)
            XCTAssertFalse(missing.isReported)
        }
    }

    /// §4.1: typical inside the band; watch = outside by ≤ 25 % of the band width; outside beyond that.
    func testMetricValueStatusFollowsTheBandRule() {
        XCTAssertEqual(Samples.metricValue(.cadence, value: 170).status, .typical)
        let watch = Samples.metricValue(.cadence, value: 158)             // band 162–180, width 18: 4 below = 22 %
        XCTAssertEqual(watch.status, .watch)
        XCTAssertEqual(watch.distanceOutside, 4.0 / 18, accuracy: 1e-12)
        let outside = Samples.metricValue(.cadence, value: 150)           // 12 below = 67 %
        XCTAssertEqual(outside.status, .outside)
        XCTAssertEqual(outside.distanceOutside, 12.0 / 18, accuracy: 1e-12)
        XCTAssertEqual(Samples.metricValue(.cadence, value: 184.5).status, .watch, "exactly 25 % of the width is still watch")
        XCTAssertEqual(Samples.metricValue(.cadence, value: 184.6).status, .outside)
        XCTAssertEqual(Samples.bandStatus(value: 5, in: ValueInterval(lower: 0, upper: 8)).status, .typical)

        // Descriptive metrics have no band and no status; S9 is always typical; S2 carries centimetres too.
        XCTAssertNil(Samples.metricValue(.speed).band)
        XCTAssertEqual(Samples.metricValue(.speed).status, .notMeasured)
        let strike = Samples.metricValue(.footStrikeAngle, value: -6)
        XCTAssertEqual(strike.status, .typical, "no foot strike pattern is 'correct'")
        XCTAssertEqual(strike.annotations, [.footStrike(.forefoot)])
        XCTAssertEqual(Samples.metricValue(.footStrikeAngle).annotations, [.footStrike(.rearfoot)])
        XCTAssertEqual(Samples.metricValue(.footLandingDistance, value: 20).secondaryValue ?? 0, 18.55, accuracy: 1e-9)

        // Explicit choices win over the defaults.
        XCTAssertEqual(Samples.metricValue(.cadence, value: 170, status: .watch).status, .watch)
        XCTAssertNil(Samples.metricValue(.cadence, band: .some(nil)).band)
        let custom = AppliedBand(primary: ValueInterval(lower: 100, upper: 110), source: .personal, grades: [.a])
        XCTAssertEqual(Samples.metricValue(.cadence, value: 170, band: custom).status, .outside)
        XCTAssertEqual(Samples.metricValue(.cadence, interval95HalfWidth: 2).interval95, ValueInterval(lower: 169, upper: 173))
    }

    func testReferenceBandsAreTheSpecSeedBandsAndTypicalValuesSitInside() {
        XCTAssertEqual(Samples.referenceBand(for: .cadence)?.primary, ValueInterval(lower: 162, upper: 180))
        XCTAssertEqual(Samples.referenceBand(for: .groundContactTime)?.primary, ValueInterval(lower: 225, upper: 275))
        XCTAssertEqual(Samples.referenceBand(for: .peakStanceKneeFlexion)?.grades, [.b])
        XCTAssertEqual(Samples.referenceBand(for: .footLandingDistance)?.gradeLabel, "B/C")
        for metric in MetricID.allCases {
            if let band = Samples.referenceBand(for: metric) {
                XCTAssertTrue(band.primary.contains(Samples.typicalValue(for: metric)), metric.rawValue)
            }
        }
    }

    func testGaitAnalysisSampleIsARegularAlternatingGait() {
        let gait = Samples.gaitAnalysis(stepCount: 8, cadenceSPM: 180, contactTimeMs: 200)
        XCTAssertEqual(gait.steps.count, 8)
        XCTAssertEqual(gait.events.count, 16)
        XCTAssertEqual(gait.passes.count, 1)
        XCTAssertEqual(gait.nearSide, .right)
        XCTAssertEqual(gait.validNearSideSteps.count, 4)
        for (step, next) in zip(gait.steps, gait.steps.dropFirst()) {
            XCTAssertEqual(next.side, step.side.opposite)
            XCTAssertEqual(step.stepTime ?? 0, 1.0 / 3, accuracy: 1e-12)
            XCTAssertEqual(step.contactTime ?? 0, 0.2, accuracy: 1e-12)
        }
        XCTAssertNil(gait.steps.last?.stepTime)
        XCTAssertEqual(gait.events, gait.events.sorted { $0.time < $1.time })
        XCTAssertTrue(Samples.gaitAnalysis(stepCount: 0).steps.isEmpty)
    }

    func testSessionAnalysisDefaultsAreCompleteAndSurviveCoding() throws {
        let session = Samples.sessionAnalysis()
        XCTAssertEqual(Set(session.metrics.map(\.metric)), Set(MetricID.mvpSideMetrics))
        XCTAssertEqual(session.focus.state, .nothingStandsOut)
        XCTAssertTrue(session.focus.items.isEmpty)
        XCTAssertEqual(session.speedMetersPerSecond, 3.3)
        XCTAssertEqual(session.value(for: .cadence)?.value, 171)
        XCTAssertEqual(session, Samples.sessionAnalysis(), "deterministic")
        let decoded = try JSONDecoder().decode(SessionAnalysis.self, from: JSONEncoder().encode(session))
        XCTAssertEqual(decoded, session)

        // Too few confident metrics → the honest focus state.
        let thin = Samples.sessionAnalysis(metrics: Samples.typicalMetrics(tier: .low))
        XCTAssertEqual(thin.focus.state, .notEnoughConfidence)
        let focus = FocusSelection(state: .priorities, items: [FocusItem(metric: .cadence, direction: .belowBand, distanceOutside: 0.4, score: 0.24)])
        let overridden = Samples.sessionAnalysis(metrics: Samples.typicalMetrics(overrides: [.cadence: 150]), focus: focus, warnings: [.speedUnknown], speedMetersPerSecond: nil)
        XCTAssertEqual(overridden.focus, focus)
        XCTAssertEqual(overridden.value(for: .cadence)?.status, .outside)
        XCTAssertEqual(overridden.warnings, [.speedUnknown])
        XCTAssertNil(overridden.speedMetersPerSecond)
    }

    func testOtherSampleBuildersHaveUsableDefaults() {
        XCTAssertEqual(Samples.runnerProfile().legLengthCm ?? 0, 92.75, accuracy: 1e-9)
        XCTAssertEqual(Samples.standingCalibration().standingFootAngle(.left), 0)
        XCTAssertEqual(Samples.analysisVersion().poseModel, "synthetic-body-2d")
        XCTAssertEqual(Samples.captureQuality(fps: 120).frameRate, 0.85)
        XCTAssertEqual(Samples.confidence(.medium, reasons: [.lowFps]).tier, .medium)
        XCTAssertEqual(ConfidenceTier(score: Samples.confidence(.medium).score), .medium, "the score matches its tier")
        XCTAssertEqual(ConfidenceTier(score: Samples.confidence(.high).score), .high)
        XCTAssertEqual(ConfidenceTier(score: Samples.confidence(.low).score), .low)
        XCTAssertEqual(Samples.gaitEvent(.toeOff, side: .left, time: 0.5, fps: 60).frameIndex, 30)
    }
}
