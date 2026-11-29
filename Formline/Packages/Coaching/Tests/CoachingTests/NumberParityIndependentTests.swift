import Core
import XCTest
@testable import Coaching

/// Contract B6: Core owns number formatting. Every number Coaching shows must be the number Core's `UnitFormat`
/// would show on the results screen, and a summary must not contain a number that is not on that screen.
final class NumberParityIndependentTests: XCTestCase {
    private let samples: [Double] = [-12.345, -0.04, 0, 0.05, 2.5, 7.25, 31.5, 172.4, 248.6, 1234.5]

    func testStandardMetricTextIsCoreUnitFormatForEveryMetricAndPreference() {
        for units in UnitSystem.allCases {
            for convention in AngleConvention.allCases {
                let text = StandardMetricText(preferences: DisplayPreferences(units: units, angleConvention: convention))
                for metric in MetricID.allCases {
                    for sample in samples {
                        let label = "\(metric.rawValue) \(sample) \(units.rawValue) \(convention.rawValue)"
                        let jointAngle = metric.followsAngleConvention
                        XCTAssertEqual(text.valueText(sample, for: metric),
                                       jointAngle ? UnitFormat.angle(flexionDegrees: sample, convention: convention)
                                           : UnitFormat.value(sample, unit: metric.unit, system: units), label)
                        XCTAssertEqual(text.deltaText(sample, for: metric),
                                       jointAngle ? UnitFormat.angleDelta(flexionDelta: sample, convention: convention)
                                           : UnitFormat.signedDelta(sample, unit: metric.unit, system: units), label)
                        XCTAssertEqual(text.magnitudeText(sample, for: metric), UnitFormat.value(abs(sample), unit: metric.unit, system: units), label)
                        XCTAssertEqual(text.magnitudeText(-sample, for: metric), text.magnitudeText(sample, for: metric), "a size has no sign")
                    }
                    XCTAssertEqual(text.name(for: metric), metric.displayName)
                }
            }
        }
    }

    /// Hand-checked strings, so the parity test above cannot pass by both sides being wrong together.
    func testFormattingMatchesTheResultsScreenConventions() {
        let metric = StandardMetricText()
        XCTAssertEqual(metric.valueText(18.4, for: .footLandingDistance), "18% leg length")
        XCTAssertEqual(metric.valueText(7.94, for: .verticalRatio), "7.9%")
        XCTAssertEqual(metric.valueText(12.5, for: .trunkLean), "12.5°")
        XCTAssertEqual(metric.deltaText(-2.5, for: .trunkLean), "−2.5°")
        XCTAssertEqual(metric.deltaText(14.2, for: .groundContactTime), "+14 ms")
        XCTAssertEqual(metric.deltaText(0.2, for: .cadence), "0 spm", "a change that rounds to zero is unsigned")
        let included = StandardMetricText(preferences: DisplayPreferences(angleConvention: .included))
        XCTAssertEqual(included.valueText(15, for: .peakStanceKneeFlexion), "165.0°")
        XCTAssertEqual(included.valueText(4, for: .kneeFrontalAngleLeft), "176.0°", "the rear-view knee line is a joint angle too")
        XCTAssertEqual(included.deltaText(2.5, for: .kneeFrontalAngleRight), "−2.5°")
        XCTAssertEqual(included.valueText(4, for: .shankAngleAtIC), "4.0°", "a tilt against gravity has no included reading")
        let imperial = StandardMetricText(preferences: DisplayPreferences(units: .imperial))
        XCTAssertEqual(imperial.valueText(8.4, for: .verticalOscillation), "3.3 in")
        XCTAssertEqual(imperial.valueText(18.4, for: .footLandingDistance), "18% leg length", "% leg length has no imperial form")
    }

    /// "Prompt contains only values already on screen" starts with the template: every number in a result
    /// summary is either a metric value as the results screen formats it, or one end of the runner's own
    /// cadence range.
    func testEveryNumberInAResultSummaryIsOnTheResultsScreen() {
        for preferences in [DisplayPreferences(), DisplayPreferences(units: .imperial, angleConvention: .included)] {
            let text = StandardMetricText(preferences: preferences)
            let composer = SummaryComposer(text: text, flags: Fixture.allFlagsOn)
            for analysis in SummaryComposerTests.sweep() {
                var onScreen = Set<String>()
                for value in analysis.metrics {
                    guard let number = value.value else { continue }
                    let shown = value.metric.followsAngleConvention
                        ? UnitFormat.angle(flexionDegrees: number, convention: preferences.angleConvention)
                        : UnitFormat.value(number, unit: value.metric.unit, system: preferences.units)
                    onScreen.formUnion(GeneratedSummaryValidator.numbers(in: shown))
                }
                if let cadence = analysis.value(for: .cadence)?.value {
                    onScreen.insert(String(Int((cadence * 1.05).rounded())))
                    onScreen.insert(String(Int((cadence * 1.10).rounded())))
                }
                let summary = composer.resultSummary(for: analysis)
                for number in summary.allStrings.flatMap(GeneratedSummaryValidator.numbers(in:)) {
                    XCTAssertTrue(onScreen.contains(number), "“\(number)” is not on screen: \(summary.allStrings.joined(separator: " | "))")
                }
            }
        }
    }

    func testShareCardValuesAreCoreFormattedAndNeverBelowMediumConfidence() {
        let composer = SummaryComposer(flags: Fixture.allFlagsOn)
        var lines = 0
        for analysis in SummaryComposerTests.sweep() {
            for line in composer.shareCard(for: analysis).metricLines {
                let value = analysis.value(for: line.metric)
                let number = value?.value ?? .nan
                let expected = line.metric.followsAngleConvention
                    ? UnitFormat.angle(flexionDegrees: number, convention: .flexion)
                    : UnitFormat.value(number, unit: line.metric.unit, system: .metric)
                XCTAssertEqual(line.valueText, expected)
                XCTAssertEqual(line.name, line.metric.displayName)
                XCTAssertEqual(line.confidence, value?.confidence.tier)
                XCTAssertTrue(line.confidence == .medium || line.confidence == .high)
                XCTAssertNotEqual(line.metric, .footStrikeAngle)
                lines += 1
            }
        }
        XCTAssertGreaterThan(lines, 300)
    }
}
