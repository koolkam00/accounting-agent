import Core
import XCTest
@testable import DesignSystem

final class FormattingTests: XCTestCase {
    func testVisibleNumbersRoundHalfAwayFromZero() {
        XCTAssertEqual(DisplayNumber.visible(172), "172")
        XCTAssertEqual(DisplayNumber.visible(171.5), "172")
        XCTAssertEqual(DisplayNumber.visible(8.44, fractionDigits: 1), "8.4")
        XCTAssertEqual(DisplayNumber.visible(8.45, fractionDigits: 1), "8.5")
        XCTAssertEqual(DisplayNumber.visible(3, fractionDigits: 2), "3.00")
        XCTAssertEqual(DisplayNumber.visible(0.05, fractionDigits: 2), "0.05")
    }

    func testNegativeNumbersUseARealMinusSignAndNeverMinusZero() {
        XCTAssertEqual(DisplayNumber.visible(-2), "\u{2212}2")
        XCTAssertEqual(DisplayNumber.visible(-0.2), "0")
        XCTAssertEqual(DisplayNumber.spoken(-2), "minus 2")
        XCTAssertEqual(DisplayNumber.spoken(-0.2), "0")
    }

    func testNonFiniteNumbersShowADashNotANumber() {
        XCTAssertEqual(DisplayNumber.visible(.nan), "\u{2013}")
        XCTAssertEqual(DisplayNumber.visible(.infinity), "\u{2013}")
        XCTAssertEqual(DisplayNumber.visible(1e15), "\u{2013}", "too large for Core to format")
        XCTAssertEqual(DisplayNumber.spoken(.nan), "no value")
    }

    /// One placeholder glyph in the whole app: the design system uses Core's.
    func testMissingPlaceholderIsCoresPlaceholder() {
        XCTAssertEqual(DisplayNumber.missing, NumberText.placeholder)
        XCTAssertFalse(DisplayNumber.missing.contains { $0.isNumber }, "a missing value never looks like a number")
    }

    /// The design system and Core's `UnitFormat` must never round the same number differently.
    func testDigitsAreExactlyCoresFixedPointText() {
        let values: [Double] = [0, 0.004, 0.005, 0.049, 0.05, 0.125, 0.5, 1, 1.5, 2.5, 2.675, 8.44, 8.45, 17, 171.5, 172, 999.95, 12_345.678]
        for digits in 0...3 {
            for magnitude in values {
                for value in [magnitude, -magnitude] {
                    XCTAssertEqual(DisplayNumber.visible(value, fractionDigits: digits), NumberText.fixed(value, decimals: digits),
                                   "\(value) at \(digits) digits")
                }
            }
        }
    }

    func testIsWhole() {
        XCTAssertTrue(DisplayNumber.isWhole(12, fractionDigits: 0))
        XCTAssertTrue(DisplayNumber.isWhole(12.4, fractionDigits: 0), "nothing is shown after the point at 0 digits")
        XCTAssertTrue(DisplayNumber.isWhole(12, fractionDigits: 1))
        XCTAssertTrue(DisplayNumber.isWhole(12.04, fractionDigits: 1), "rounds to 12.0")
        XCTAssertFalse(DisplayNumber.isWhole(12.5, fractionDigits: 1))
        XCTAssertFalse(DisplayNumber.isWhole(.nan, fractionDigits: 1))
    }

    func testRanges() {
        XCTAssertEqual(DisplayNumber.visibleRange(162, 180), "162–180")
        XCTAssertEqual(DisplayNumber.visibleRange(-2, 8), "\u{2212}2 to 8")
        XCTAssertEqual(DisplayNumber.spokenRange(162, 180), "162 to 180")
        XCTAssertEqual(DisplayNumber.spokenRange(-2, 8), "minus 2 to 8")
    }

    func testDigitsAvoidingZeroAddsOnlyWhatIsNeeded() {
        XCTAssertEqual(DisplayNumber.digitsAvoidingZero(3, fractionDigits: 0), 0)
        XCTAssertEqual(DisplayNumber.digitsAvoidingZero(0.3, fractionDigits: 0), 1)
        XCTAssertEqual(DisplayNumber.digitsAvoidingZero(0.04, fractionDigits: 0), 2)
        XCTAssertEqual(DisplayNumber.digitsAvoidingZero(0.0001, fractionDigits: 0), 0, "gives up after two extra digits")
        XCTAssertEqual(DisplayNumber.digitsAvoidingZero(0, fractionDigits: 1), 1)
    }

    func testUnitTextForEveryCanonicalUnit() {
        for unit in MetricUnit.allCases {
            let names = UnitText.spokenNames(for: unit)
            XCTAssertFalse(names.singular.isEmpty)
            XCTAssertFalse(names.plural.isEmpty)
        }
        for metric in MetricID.allCases {
            let unit = UnitText(metric: metric)
            XCTAssertEqual(unit.symbol, metric.unitSymbol, "symbol comes from Core")
            XCTAssertFalse(unit.spokenPlural.isEmpty)
        }
    }

    func testUnitJoining() {
        let spm = UnitText(metric: .cadence)
        XCTAssertEqual(spm.visible(172), "172 spm")
        XCTAssertEqual(spm.spoken(172), "172 steps per minute")
        XCTAssertEqual(spm.spoken(1), "1 step per minute")

        let degrees = UnitText(metric: .trunkLean)
        XCTAssertEqual(degrees.visible(8), "8°")
        XCTAssertEqual(degrees.spoken(1), "1 degree")
        XCTAssertEqual(degrees.spoken(-1), "minus 1 degree")
        XCTAssertEqual(degrees.spoken(8), "8 degrees")

        XCTAssertEqual(UnitText(metric: .footLandingDistance).visible(18), "18% leg length")
        XCTAssertEqual(UnitText(metric: .footLandingDistance).spoken(18), "18 percent of leg length")
        XCTAssertEqual(UnitText(metric: .verticalOscillation).visible(8.4, fractionDigits: 1), "8.4 cm")
        XCTAssertEqual(UnitText.none.visible(3), "3")
        XCTAssertEqual(UnitText.none.spoken(3), "3")
    }

    func testIntervalTextPlusMinus() {
        let spm = UnitText(metric: .cadence)
        let model = IntervalTextModel.plusMinus(interval95: ValueInterval(lower: 169, upper: 175), unit: spm)
        XCTAssertEqual(model.text, "±3 spm")
        XCTAssertEqual(model.accessibilityLabel, "plus or minus 3 steps per minute")
        XCTAssertEqual(IntervalTextModel.plusMinus(-3, unit: spm).text, "±3 spm", "a half-width has no sign")
    }

    /// §4.2 S8: at 60 fps the value is labelled "Estimate ±17 ms".
    func testIntervalTextWithEstimatePrefixMatchesTheSpecWording() {
        let model = IntervalTextModel.plusMinus(17, unit: UnitText(metric: .groundContactTime), prefix: "Estimate")
        XCTAssertEqual(model.text, "Estimate ±17 ms")
        XCTAssertEqual(model.accessibilityLabel, "Estimate plus or minus 17 milliseconds")
    }

    /// Honesty: an uncertainty is never rounded down to "±0".
    func testIntervalTextNeverShowsPlusMinusZeroForARealInterval() {
        let model = IntervalTextModel.plusMinus(0.3, unit: UnitText(metric: .cadence))
        XCTAssertEqual(model.text, "±0.3 spm")
        XCTAssertEqual(model.accessibilityLabel, "plus or minus 0.3 steps per minute")
    }

    /// Honesty: an interval with no width, or with a bound that is not a number, is not shown at all.
    func testIntervalsWithNothingToShowAreNotDisplayable() {
        let spm = UnitText(metric: .cadence)
        XCTAssertTrue(IntervalTextModel.plusMinus(3, unit: spm).isDisplayable)
        XCTAssertTrue(IntervalTextModel.plusMinus(0.3, unit: spm).isDisplayable, "shown as ±0.3")
        XCTAssertTrue(IntervalTextModel.plusMinus(17, unit: UnitText(metric: .groundContactTime), prefix: "Estimate").isDisplayable)
        XCTAssertFalse(IntervalTextModel.plusMinus(0, unit: spm).isDisplayable)
        XCTAssertFalse(IntervalTextModel.plusMinus(0.0001, unit: spm).isDisplayable, "would still be written as ±0")
        XCTAssertFalse(IntervalTextModel.plusMinus(.nan, unit: spm).isDisplayable)
        XCTAssertFalse(IntervalTextModel.plusMinus(.infinity, unit: spm).isDisplayable)
        XCTAssertFalse(IntervalTextModel.plusMinus(interval95: ValueInterval(lower: 172, upper: 172), unit: spm).isDisplayable)
        XCTAssertTrue(IntervalTextModel.range(ValueInterval(lower: 169, upper: 175), unit: spm).isDisplayable)
        XCTAssertFalse(IntervalTextModel.range(ValueInterval(lower: 172, upper: 172), unit: spm).isDisplayable)
        XCTAssertFalse(IntervalTextModel.range(ValueInterval(lower: 169, upper: .infinity), unit: spm).isDisplayable)
    }

    func testIntervalTextRange() {
        let model = IntervalTextModel.range(ValueInterval(lower: 169, upper: 175), unit: UnitText(metric: .cadence))
        XCTAssertEqual(model.text, "169–175 spm")
        XCTAssertEqual(model.accessibilityLabel, "169 to 175 steps per minute")
    }

    func testSentenceHelpers() {
        XCTAssertEqual(Sentences.join(["Note", " Pain ", "", "See a physio."]), "Note. Pain. See a physio.")
        XCTAssertEqual(Sentences.join(["Your Focus:", "Cadence"]), "Your Focus: Cadence.")
        XCTAssertEqual(Sentences.list(["172 spm", "", "High confidence"]), "172 spm, High confidence")
        XCTAssertEqual(Sentences.join([]), "")
    }
}
