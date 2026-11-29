import Core
import Foundation
import TestSupport
import XCTest
@testable import MetricsKit

final class MetricPresenterTests: XCTestCase {
    private var catalog: BandsCatalog!

    override func setUpWithError() throws {
        catalog = try Fixtures.catalog()
    }

    private func presenter(units: UnitSystem = .metric, angles: AngleConvention = .flexion) -> MetricPresenter {
        MetricPresenter(preferences: DisplayPreferences(units: units, angleConvention: angles), bands: catalog)
    }

    // MARK: - Values and rounding

    /// "value with sensible rounding, unit": no more digits than the measurement supports.
    func testValueRoundingAndUnits() {
        let metric = presenter()
        let cases: [(MetricID, Double, String, String, String)] = [
            (.cadence, 171.6, "172 spm", "172", "spm"),
            (.footLandingDistance, 17.5, "18% leg length", "18", "% leg length"),
            (.shankAngleAtIC, 5.25, "5.3°", "5.3", "°"),
            (.kneeFlexionAtIC, 15.04, "15.0°", "15.0", "°"),
            (.trunkLean, -2.46, "\u{2212}2.5°", "\u{2212}2.5", "°"),
            (.verticalOscillation, 8.44, "8.4 cm", "8.4", "cm"),
            (.verticalRatio, 6.95, "7.0%", "7.0", "%"),
            (.groundContactTime, 249.6, "250 ms", "250", "ms"),
            (.dutyFactor, 35.42, "35.4%", "35.4", "%"),
            (.footStrikeAngle, 16.04, "16.0°", "16.0", "°"),
            (.speed, 3.333, "3.33 m/s", "3.33", "m/s"),
            (.stepLength, 116.47, "116.5 cm", "116.5", "cm"),
        ]
        for (id, number, text, numberText, unit) in cases {
            let shown = metric.present(Samples.metricValue(id, value: number))
            XCTAssertEqual(shown.valueText, text, id.rawValue)
            XCTAssertEqual(shown.numberText, numberText, id.rawValue)
            XCTAssertEqual(shown.unitText, unit, id.rawValue)
            XCTAssertEqual(shown.title, id.displayName)
            XCTAssertEqual(shown.id, id)
        }
    }

    /// "± interval": half the width of the 95 % interval, in the value's unit.
    func testIntervalText() {
        let metric = presenter()
        XCTAssertEqual(metric.present(Samples.metricValue(.cadence, value: 172, interval95HalfWidth: 2.4)).intervalText, "±2 spm")
        XCTAssertEqual(metric.present(Samples.metricValue(.kneeFlexionAtIC, value: 15, interval95HalfWidth: 1.26)).intervalText, "±1.3°")
        XCTAssertEqual(metric.present(Samples.metricValue(.verticalOscillation, value: 8, interval95HalfWidth: 0.42)).intervalText, "±0.4 cm")
        // A real interval never reads "±0": one more decimal is shown instead.
        XCTAssertEqual(metric.present(Samples.metricValue(.cadence, value: 172, interval95HalfWidth: 0.3)).intervalText, "±0.3 spm")
        XCTAssertEqual(metric.present(Samples.metricValue(.cadence, value: 172, interval95HalfWidth: 0)).intervalText, "±0 spm")
        // No interval (fewer than 5 steps) → nothing.
        XCTAssertNil(metric.present(Samples.metricValue(.cadence, value: 172)).intervalText)
    }

    /// S8 at 60 fps is 'labelled "Estimate ±17 ms"'.
    func testEstimateLabel() {
        let value = Samples.metricValue(.groundContactTime, value: 238, tier: .low, reasons: [.contactTimeEstimate],
                                        interval95HalfWidth: 3, annotations: [.estimatePlusMinus(17)])
        let shown = presenter().present(value)
        XCTAssertEqual(shown.valueText, "238 ms")
        XCTAssertEqual(shown.intervalText, "Estimate ±17 ms")
        XCTAssertNil(shown.statusText, "no status chip at low confidence")
        XCTAssertEqual(shown.confidenceText, "Low confidence")
        XCTAssertEqual(shown.reasonTexts, [MetricCopy.text(for: .contactTimeEstimate)])
        XCTAssertEqual(shown.annotationTexts, [], "the estimate is shown once, as the interval")
    }

    /// "secondary value": S2 also in centimetres; speed also as pace.
    func testSecondaryValues() {
        let landing = presenter().present(Samples.metricValue(.footLandingDistance, value: 16))
        XCTAssertEqual(landing.valueText, "16% leg length")
        XCTAssertEqual(landing.secondaryText, "14.8 cm", "16 % of a 92.75 cm leg")
        XCTAssertEqual(presenter(units: .imperial).present(Samples.metricValue(.footLandingDistance, value: 16)).secondaryText, "5.8 in")
        XCTAssertEqual(presenter().present(Samples.metricValue(.speed, value: 3.3)).secondaryText, "5:03 /km")
        XCTAssertEqual(presenter(units: .imperial).present(Samples.metricValue(.speed, value: 3.3)).secondaryText, "8:08 /mi")
        XCTAssertNil(presenter().present(Samples.metricValue(.cadence)).secondaryText)
    }

    // MARK: - Bands

    func testBandText() throws {
        let metric = presenter()
        // Speed-aware bands say so; fixed bands do not claim to be pace-specific.
        XCTAssertEqual(metric.present(Samples.metricValue(.cadence)).bandText, "Typical for runners at your pace: 162–180 spm")
        XCTAssertEqual(metric.present(Samples.metricValue(.groundContactTime)).bandText, "Typical for runners at your pace: 225–275 ms")
        XCTAssertEqual(metric.present(Samples.metricValue(.footLandingDistance)).bandText, "Typical range: 10–25% leg length")
        XCTAssertEqual(metric.present(Samples.metricValue(.shankAngleAtIC)).bandText, "Typical range: 0–8°")
        XCTAssertEqual(metric.present(Samples.metricValue(.verticalOscillation)).bandText, "Typical range: 6–10 cm")
        // Interpolated edges are rounded like values.
        let interpolated = try XCTUnwrap(catalog.populationBand(for: .cadence, speed: 3.0))
        XCTAssertEqual(metric.present(Samples.metricValue(.cadence, band: .some(interpolated))).bandText, "Typical for runners at your pace: 159–177 spm")
        // Descriptive metrics have no band text.
        XCTAssertNil(metric.present(Samples.metricValue(.speed)).bandText)
        XCTAssertNil(metric.present(Samples.metricValue(.footStrikeAngle)).bandText)
        // Speed unknown → the 3.3 m/s row, and the text says so.
        let unknown = Samples.metricValue(.cadence, reasons: [.speedUnknown], annotations: [.defaultSpeedBand])
        XCTAssertEqual(metric.present(unknown).bandText, "Typical at an easy pace (your speed is unknown): 162–180 spm")
        // A negative edge is written with "to", not a second dash.
        let symmetric = AppliedBand(primary: ValueInterval(lower: -10, upper: 10), source: .population, grades: [.c])
        XCTAssertEqual(metric.present(Samples.metricValue(.symmetryFootLanding, band: .some(symmetric))).bandText, "Typical range: \u{2212}10 to 10%")
        // Without the catalog the presenter cannot know which bands follow pace and claims nothing.
        let plain = MetricPresenter(preferences: DisplayPreferences())
        XCTAssertEqual(plain.present(Samples.metricValue(.cadence)).bandText, "Typical range: 162–180 spm")
    }

    /// With a personal baseline the runner's band is primary and the population band secondary.
    func testPersonalBandText() {
        let band = AppliedBand(primary: ValueInterval(lower: 166.5, upper: 173.5), source: .personal,
                               secondary: ValueInterval(lower: 162, upper: 180), grades: [.c])
        let shown = presenter().present(Samples.metricValue(.cadence, value: 176, band: .some(band)))
        XCTAssertEqual(shown.bandText, "Your usual range: 167–174 spm")
        XCTAssertEqual(shown.secondaryBandText, "Typical for runners at your pace: 162–180 spm")
        XCTAssertEqual(shown.statusText, "Outside your usual range")
        XCTAssertEqual(shown.evidenceGradeText, "Evidence grade C")
        XCTAssertEqual(presenter().present(Samples.metricValue(.footLandingDistance)).evidenceGradeText, "Evidence grade B/C")
    }

    // MARK: - Angle convention

    /// "joint angles S4/S5 switch to the included angle when the setting says so, lean angles do not."
    func testAngleConvention() {
        let flexion = presenter(angles: .flexion)
        let included = presenter(angles: .included)
        // S4 and S5: 15° of flexion is 165° included; the band swaps its ends.
        let knee = Samples.metricValue(.kneeFlexionAtIC, value: 15)
        XCTAssertEqual(flexion.present(knee).valueText, "15.0°")
        XCTAssertEqual(included.present(knee).valueText, "165.0°")
        XCTAssertEqual(included.present(knee).numberText, "165.0")
        XCTAssertEqual(flexion.present(knee).bandText, "Typical range: 10–25°")
        XCTAssertEqual(included.present(knee).bandText, "Typical range: 155–170°")
        XCTAssertEqual(flexion.present(knee).conventionNote, "0° is a straight leg.")
        XCTAssertEqual(included.present(knee).conventionNote, "180° is a straight leg.")
        let peak = Samples.metricValue(.peakStanceKneeFlexion, value: 43, interval95HalfWidth: 1.5)
        XCTAssertEqual(included.present(peak).valueText, "137.0°")
        XCTAssertEqual(included.present(peak).bandText, "Typical range: 130–145°")
        XCTAssertEqual(included.present(peak).intervalText, "±1.5°", "the convention never changes a size")
        // Lean and tilt angles read the same in both conventions.
        for (metric, number, text) in [(MetricID.shankAngleAtIC, 5.0, "5.0°"), (.trunkLean, 7.0, "7.0°"), (.footStrikeAngle, 14.0, "14.0°")] {
            let value = Samples.metricValue(metric, value: number)
            XCTAssertEqual(included.present(value).valueText, text, metric.rawValue)
            XCTAssertEqual(included.present(value), flexion.present(value), "\(metric.rawValue) must not follow the angle convention")
            XCTAssertNil(included.present(value).conventionNote)
        }
        // Changes: 2.5° more flexion is an included angle 2.5° smaller.
        XCTAssertEqual(flexion.deltaText(2.5, for: .kneeFlexionAtIC), "+2.5°")
        XCTAssertEqual(included.deltaText(2.5, for: .kneeFlexionAtIC), "\u{2212}2.5°")
        XCTAssertEqual(included.deltaText(2.5, for: .trunkLean), "+2.5°")
    }

    // MARK: - Imperial

    /// "imperial conversions": centimetres become inches; everything else reads the same.
    func testImperialUnits() {
        let imperial = presenter(units: .imperial)
        let bounce = imperial.present(Samples.metricValue(.verticalOscillation, value: 8.4, interval95HalfWidth: 0.5))
        XCTAssertEqual(bounce.valueText, "3.3 in")
        XCTAssertEqual(bounce.numberText, "3.3")
        XCTAssertEqual(bounce.unitText, "in")
        XCTAssertEqual(bounce.intervalText, "±0.2 in")
        XCTAssertEqual(bounce.bandText, "Typical range: 2.4–3.9 in")
        XCTAssertEqual(imperial.present(Samples.metricValue(.stepLength, value: 116.5)).valueText, "45.9 in")
        for metric in [MetricID.cadence, .kneeFlexionAtIC, .groundContactTime, .verticalRatio, .footLandingDistance] {
            let value = Samples.metricValue(metric)
            XCTAssertEqual(imperial.present(value).valueText, presenter().present(value).valueText, metric.rawValue)
            XCTAssertEqual(imperial.present(value).bandText, presenter().present(value).bandText, metric.rawValue)
        }
        XCTAssertEqual(imperial.present(Samples.metricValue(.speed, value: 3.3)).valueText, "3.30 m/s")
    }

    // MARK: - Status, confidence, annotations

    func testStatusConfidenceAndAnnotations() {
        let metric = presenter()
        let typical = metric.present(Samples.metricValue(.cadence, value: 171))
        XCTAssertEqual(typical.statusText, "Typical for your pace")
        XCTAssertEqual(typical.confidenceText, "High confidence")
        XCTAssertEqual(metric.present(Samples.metricValue(.cadence, value: 183, tier: .medium)).statusText, "Worth watching")
        XCTAssertEqual(metric.present(Samples.metricValue(.cadence, value: 196)).statusText, "Outside the usual range")
        // Descriptive metrics and low confidence: no chip.
        XCTAssertNil(metric.present(Samples.metricValue(.speed)).statusText)
        XCTAssertNil(metric.present(Samples.metricValue(.cadence, value: 196, tier: .low)).statusText)
        // Annotations and reasons become lines of text.
        let fallback = metric.present(Samples.metricValue(.footLandingDistance, value: 32, tier: .low, reasons: [.noFootModel], annotations: [.ankleFallback]))
        XCTAssertEqual(fallback.annotationTexts, ["Measured from the ankle, without heel and toe points"])
        XCTAssertEqual(fallback.reasonTexts, ["Heel and toe points were not available, so the ankle was used instead."])
        let strike = metric.present(Samples.metricValue(.footStrikeAngle, value: 14))
        XCTAssertEqual(strike.annotationTexts, ["Heel-first landing"])
        XCTAssertEqual(strike.statusText, "Typical for your pace")
    }

    func testNotReported() {
        let shown = presenter().present(.notReported(.footStrikeAngle, reasons: [.noFootModel]))
        XCTAssertNil(shown.valueText)
        XCTAssertNil(shown.numberText)
        XCTAssertNil(shown.unitText)
        XCTAssertNil(shown.intervalText)
        XCTAssertNil(shown.bandText)
        XCTAssertNil(shown.statusText)
        XCTAssertEqual(shown.confidenceText, "Not reported")
        XCTAssertEqual(shown.reasonTexts, ["Heel and toe points were not available, so the ankle was used instead."])
        XCTAssertEqual(shown.spokenSummary, "Foot strike: not reported. Heel and toe points were not available, so the ankle was used instead.")
    }

    func testSpokenSummaryReadsAsSentences() {
        let value = Samples.metricValue(.cadence, value: 172, interval95HalfWidth: 2)
        XCTAssertEqual(presenter().present(value).spokenSummary, "Cadence: 172 spm. Plus or minus 2 spm. Typical for your pace. High confidence.")
    }

    // MARK: - Comparison

    func testComparisonPresentation() {
        let metric = presenter()
        let real = metric.present(MetricComparison(metric: .groundContactTime, before: 252, after: 238, delta: -14, minimumDetectableChange: 8, verdict: .realChange))
        XCTAssertEqual(real.beforeText, "252 ms")
        XCTAssertEqual(real.afterText, "238 ms")
        XCTAssertEqual(real.deltaText, "\u{2212}14 ms")
        XCTAssertEqual(real.minimumDetectableChangeText, "Smallest real change: 8 ms")
        XCTAssertEqual(real.verdictText, "Real change")
        let noise = metric.present(MetricComparison(metric: .cadence, before: 170, after: 172, delta: 2, minimumDetectableChange: 3, verdict: .withinNoise))
        XCTAssertEqual(noise.deltaText, "+2 spm")
        XCTAssertEqual(noise.verdictText, "Within noise")
        let none = metric.present(MetricComparison(metric: .trunkLean, before: 7, after: nil, delta: nil, minimumDetectableChange: 2, verdict: nil))
        XCTAssertNil(none.verdictText)
        XCTAssertNil(none.afterText)
        XCTAssertNil(none.deltaText)
        XCTAssertEqual(none.verdictExplanation, MetricCopy.noVerdict)
        // Joint angles follow the convention, including the sign of the change.
        let included = presenter(angles: .included).present(MetricComparison(metric: .kneeFlexionAtIC, before: 12, after: 16, delta: 4,
                                                                             minimumDetectableChange: 3, verdict: .realChange))
        XCTAssertEqual(included.beforeText, "168.0°")
        XCTAssertEqual(included.afterText, "164.0°")
        XCTAssertEqual(included.deltaText, "\u{2212}4.0°")
        XCTAssertEqual(included.minimumDetectableChangeText, "Smallest real change: 3.0°")
    }

    /// Everything the presenter can say about a real analysis passes the copy lint.
    func testPresentedStringsPassTheCopyLint() throws {
        var strings: [String] = []
        var config = SyntheticRunnerConfig.overstrider.clip(fps: 60)
        config.includeFootKeypoints = false
        for scenario in [try Scenario(SyntheticRunnerConfig.overstrider.clip(fps: 240), catalog: catalog), try Scenario(config, catalog: catalog)] {
            for units in UnitSystem.allCases {
                for angles in AngleConvention.allCases {
                    for shown in presenter(units: units, angles: angles).present(Array(scenario.values.values)) {
                        strings += [shown.title, shown.valueText, shown.intervalText, shown.secondaryText, shown.bandText, shown.secondaryBandText,
                                    shown.statusText, shown.confidenceText, shown.evidenceGradeText, shown.conventionNote, shown.spokenSummary]
                            .compactMap { $0 }
                        strings += shown.reasonTexts + shown.annotationTexts
                    }
                }
            }
        }
        XCTAssertGreaterThan(strings.count, 200)
        for text in strings {
            XCTAssertEqual(CopySafety.violations(in: text), [], text)
        }
    }
}
