import Core
import XCTest
@testable import DesignSystem

final class BandGaugeModelTests: XCTestCase {
    private let spm = UnitText(metric: .cadence)
    private let tolerance = 1e-12

    private func cadence(_ value: Double?) -> BandGaugeModel {
        BandGaugeModel(value: value, primaryBand: ValueInterval(lower: 162, upper: 180), unit: spm)
    }

    /// The task's example: "172 steps per minute, typical band 162 to 180".
    func testAccessibilityValueReadsValueUnitAndBand() {
        XCTAssertEqual(cadence(172).accessibilityValue, "172 steps per minute, typical band 162 to 180")
    }

    func testAccessibilityValueWithoutAValueSaysNotMeasured() {
        XCTAssertEqual(cadence(nil).accessibilityValue, "Not measured, typical band 162 to 180")
        XCTAssertNil(cadence(nil).valueFraction)
        XCTAssertNil(cadence(nil).valueText)
        XCTAssertNil(cadence(.nan).value, "a non-finite value is treated as no value")
    }

    /// §4.1 personal baseline: the runner's rolling band is primary, the population band secondary.
    func testPersonalPrimaryBandNamesBothBands() {
        let model = BandGaugeModel(value: 171, primaryBand: ValueInterval(lower: 166, upper: 176), primarySource: .personal,
                                   secondaryBand: ValueInterval(lower: 162, upper: 180), unit: spm)
        XCTAssertEqual(model.accessibilityValue,
                       "171 steps per minute, your usual band 166 to 176, typical band for runners at your pace 162 to 180")
        XCTAssertEqual(model.primaryCaption, "Your usual band 166–176 spm")
        XCTAssertEqual(model.secondaryCaption, "Runners at your pace 162–180 spm")
    }

    func testCaptionsAndValueText() {
        XCTAssertEqual(cadence(172).primaryCaption, "Typical band 162–180 spm")
        XCTAssertNil(cadence(172).secondaryCaption)
        XCTAssertEqual(cadence(172).valueText, "172 spm")
        let lean = BandGaugeModel(value: -1, primaryBand: ValueInterval(lower: 3, upper: 12), unit: UnitText(metric: .trunkLean))
        XCTAssertEqual(lean.valueText, "\u{2212}1°")
        XCTAssertEqual(lean.accessibilityValue, "minus 1 degree, typical band 3 to 12")
    }

    func testDomainContainsEverythingDrawnWithPadding() {
        for value in [100.0, 150, 162, 172, 180, 200, 400] {
            let model = BandGaugeModel(value: value, primaryBand: ValueInterval(lower: 162, upper: 180),
                                       secondaryBand: ValueInterval(lower: 155, upper: 190), unit: spm)
            let domain = model.domain
            XCTAssertLessThan(domain.lower, min(value, 155))
            XCTAssertGreaterThan(domain.upper, max(value, 190))
            let fraction = model.valueFraction ?? -1
            XCTAssertGreaterThan(fraction, 0, "the marker never sits on the very end of the bar")
            XCTAssertLessThan(fraction, 1)
        }
    }

    func testFractionsAreMonotonicAndClamped() {
        let model = cadence(172)
        XCTAssertEqual(model.fraction(for: -1_000), 0)
        XCTAssertEqual(model.fraction(for: 1_000), 1)
        XCTAssertLessThan(model.fraction(for: 162), model.fraction(for: 172))
        XCTAssertLessThan(model.fraction(for: 172), model.fraction(for: 180))
        XCTAssertEqual(model.primaryFractions.lowerBound, model.fraction(for: 162), accuracy: tolerance)
        XCTAssertEqual(model.primaryFractions.upperBound, model.fraction(for: 180), accuracy: tolerance)
        XCTAssertNil(model.secondaryFractions)
    }

    func testValueInsideTheBandSitsInsideTheBandSegment() {
        let model = cadence(172)
        let fraction = model.valueFraction ?? -1
        XCTAssertTrue(model.primaryFractions.contains(fraction))
        // Domain is 162…180 padded by 15 % of 18 on each side: 159.3…182.7.
        XCTAssertEqual(model.domain.lower, 159.3, accuracy: 1e-9)
        XCTAssertEqual(model.domain.upper, 182.7, accuracy: 1e-9)
        XCTAssertEqual(fraction, (172 - 159.3) / 23.4, accuracy: 1e-9)
    }

    func testValueOutsideTheBandSitsOutsideTheBandSegment() {
        let high = cadence(195)
        XCTAssertGreaterThan(high.valueFraction ?? 0, high.primaryFractions.upperBound)
        let low = cadence(150)
        XCTAssertLessThan(low.valueFraction ?? 1, low.primaryFractions.lowerBound)
    }

    /// A band limit that is infinite or not a number must never trap; fractions stay ordered and inside 0…1.
    func testDegenerateBandLimitsNeverTrap() {
        let limits: [(Double, Double)] = [
            (-.infinity, 180), (162, .infinity), (-.infinity, .infinity), (.nan, 180), (162, .nan), (.nan, .nan),
            (-.greatestFiniteMagnitude, .greatestFiniteMagnitude),
        ]
        for (lower, upper) in limits {
            for value in [nil, 172.0, -.greatestFiniteMagnitude, .greatestFiniteMagnitude] as [Double?] {
                let model = BandGaugeModel(value: value, primaryBand: ValueInterval(lower: lower, upper: upper),
                                           secondaryBand: ValueInterval(lower: lower, upper: upper), unit: spm)
                let ranges = [model.primaryFractions, model.secondaryFractions ?? 0...0]
                for range in ranges {
                    XCTAssertGreaterThanOrEqual(range.lowerBound, 0)
                    XCTAssertLessThanOrEqual(range.upperBound, 1)
                }
                if let fraction = model.valueFraction {
                    XCTAssertTrue((0...1).contains(fraction))
                }
                XCTAssertFalse(model.accessibilityValue.isEmpty)
                XCTAssertFalse(model.primaryCaption.isEmpty)
            }
        }
    }

    func testZeroWidthBandStillProducesAUsableDomain() {
        let model = BandGaugeModel(value: nil, primaryBand: ValueInterval(lower: 10, upper: 10), unit: spm)
        XCTAssertGreaterThan(model.domain.width, 0)
        XCTAssertEqual(model.fraction(for: 10), 0.5, accuracy: tolerance)
        let zero = BandGaugeModel(value: nil, primaryBand: ValueInterval(lower: 0, upper: 0), unit: spm)
        XCTAssertGreaterThan(zero.domain.width, 0)
    }

    /// The gauge shows a metric at Core's precision for its unit (`MetricUnit.displayDecimals`), so it never
    /// disagrees with a row formatted by Core's `UnitFormat`; whole-number band limits stay free of ".0".
    func testMetricValueGaugeUsesCoresPrecisionAndKeepsWholeBandLimitsShort() throws {
        let band = AppliedBand(primary: ValueInterval(lower: 6, upper: 10), source: .population, grades: [.c])
        let bounce = MetricValue(metric: .verticalOscillation, value: 8.44, validStepCount: 10,
                                 confidence: ConfidenceAssessment(tier: .medium, score: 0.6), band: band, status: .typical)
        let model = try XCTUnwrap(BandGaugeModel(bounce))
        XCTAssertEqual(model.fractionDigits, MetricUnit.centimeters.displayDecimals)
        XCTAssertEqual(model.valueText, UnitFormat.value(8.44, unit: .centimeters))
        XCTAssertEqual(model.valueText, "8.4 cm")
        XCTAssertEqual(model.primaryCaption, "Typical band 6–10 cm")
        XCTAssertEqual(model.accessibilityValue, "8.4 centimetres, typical band 6 to 10")

        // A personal band is rarely whole numbers: its limits keep the value's precision.
        let personal = BandGaugeModel(value: 8.44, primaryBand: ValueInterval(lower: 7.26, upper: 9.1), primarySource: .personal,
                                      secondaryBand: ValueInterval(lower: 6, upper: 10),
                                      unit: UnitText(metric: .verticalOscillation), fractionDigits: 1)
        XCTAssertEqual(personal.primaryCaption, "Your usual band 7.3–9.1 cm")
        XCTAssertEqual(personal.secondaryCaption, "Runners at your pace 6–10 cm")
        XCTAssertEqual(personal.accessibilityValue,
                       "8.4 centimetres, your usual band 7.3 to 9.1, typical band for runners at your pace 6 to 10")

        for metric in MetricID.allCases {
            let value = MetricValue(metric: metric, value: 8, validStepCount: 10, confidence: ConfidenceAssessment(tier: .high, score: 0.9),
                                    band: band, status: .typical)
            XCTAssertEqual(BandGaugeModel(value)?.fractionDigits, metric.unit.displayDecimals, metric.rawValue)
        }
    }

    func testBuildsFromAMetricValueInCanonicalUnits() {
        let band = AppliedBand(primary: ValueInterval(lower: 162, upper: 180), source: .population, grades: [.c])
        let reported = MetricValue(metric: .cadence, value: 172, validStepCount: 12,
                                   confidence: ConfidenceAssessment(tier: .high, score: 0.9), band: band, status: .typical)
        XCTAssertEqual(BandGaugeModel(reported)?.accessibilityValue, "172 steps per minute, typical band 162 to 180")

        // Honesty: a value that is not reported is never drawn, even if a number is present by mistake.
        var hidden = reported
        hidden.confidence = .notReported([.fewSteps])
        XCTAssertNil(BandGaugeModel(hidden)?.value)

        // §4.1: "Low-confidence values never get a status chip" – nor a marker against a band.
        var low = reported
        low.confidence = ConfidenceAssessment(tier: .low, score: 0.4)
        XCTAssertNil(BandGaugeModel(low))
        var medium = reported
        medium.confidence = ConfidenceAssessment(tier: .medium, score: 0.6)
        XCTAssertEqual(BandGaugeModel(medium)?.value, 172)

        // The explicit precision still wins over Core's default.
        XCTAssertEqual(BandGaugeModel(reported, fractionDigits: 1)?.valueText, "172.0 spm")

        // Descriptive metrics have no band, so there is no gauge.
        let speed = MetricValue(metric: .speed, value: 3.3, validStepCount: 12, confidence: ConfidenceAssessment(tier: .high, score: 0.9))
        XCTAssertNil(BandGaugeModel(speed))
    }
}
