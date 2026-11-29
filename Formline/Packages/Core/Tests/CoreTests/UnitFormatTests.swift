import XCTest
@testable import Core

final class UnitFormatTests: XCTestCase {
    // MARK: - NumberText

    func testFixedDecimals() {
        XCTAssertEqual(NumberText.fixed(172.4, decimals: 0), "172")
        XCTAssertEqual(NumberText.fixed(172.5, decimals: 0), "173", "halves round away from zero")
        XCTAssertEqual(NumberText.fixed(2.5, decimals: 0), "3")
        XCTAssertEqual(NumberText.fixed(3.5, decimals: 0), "4")
        XCTAssertEqual(NumberText.fixed(8.44, decimals: 1), "8.4")
        XCTAssertEqual(NumberText.fixed(8.45, decimals: 1), "8.5", "decimal ties round away from zero, as a reader expects")
        XCTAssertEqual(NumberText.fixed(2.675, decimals: 2), "2.68")
        XCTAssertEqual(NumberText.fixed(8.449, decimals: 1), "8.4")
        XCTAssertEqual(NumberText.fixed(0.125, decimals: 2), "0.13", "0.125 is exact in binary")
        XCTAssertEqual(NumberText.fixed(3.14159265, decimals: 4), "3.1416")
        XCTAssertEqual(NumberText.fixed(7, decimals: 2), "7.00")
        XCTAssertEqual(NumberText.fixed(0.05, decimals: 3), "0.050")
        XCTAssertEqual(NumberText.fixed(1234567.891, decimals: 1), "1234567.9", "no grouping separators")
        XCTAssertEqual(NumberText.fixed(9.96, decimals: 1), "10.0", "rounding carries into the integer part")
        XCTAssertEqual(NumberText.fixed(0.999, decimals: 0), "1")
    }

    func testNegativeNumbersUseTheRealMinusSign() {
        XCTAssertEqual(NumberText.minusSign, "\u{2212}")
        XCTAssertEqual(NumberText.fixed(-2.5, decimals: 1), "\u{2212}2.5")
        XCTAssertEqual(NumberText.fixed(-2.5, decimals: 1), "−2.5")
        XCTAssertEqual(NumberText.fixed(-14, decimals: 0), "−14")
        XCTAssertFalse(NumberText.fixed(-14.2, decimals: 1).contains("-"), "never the ASCII hyphen-minus")
        XCTAssertEqual(NumberText.fixed(-0.5, decimals: 0), "−1")
    }

    func testValuesThatRoundToZeroCarryNoSign() {
        XCTAssertEqual(NumberText.fixed(-0.04, decimals: 1), "0.0")
        XCTAssertEqual(NumberText.fixed(-0.0, decimals: 1), "0.0")
        XCTAssertEqual(NumberText.fixed(0.04, decimals: 1, sign: .always), "0.0")
        XCTAssertEqual(NumberText.fixed(-0.4, decimals: 0, sign: .always), "0")
        XCTAssertEqual(NumberText.fixed(0, decimals: 0, sign: .always), "0")
    }

    func testAlwaysSignedForChanges() {
        XCTAssertEqual(NumberText.fixed(14, decimals: 0, sign: .always), "+14")
        XCTAssertEqual(NumberText.fixed(0.06, decimals: 1, sign: .always), "+0.1")
        XCTAssertEqual(NumberText.fixed(-2.5, decimals: 1, sign: .always), "−2.5")
        XCTAssertEqual(NumberText.fixed(14, decimals: 0), "14")
    }

    func testNonFiniteAndOutOfRangeGiveThePlaceholderAndDecimalsAreClamped() {
        XCTAssertEqual(NumberText.placeholder, "\u{2013}")
        XCTAssertEqual(NumberText.fixed(.nan, decimals: 1), "–")
        XCTAssertEqual(NumberText.fixed(.infinity, decimals: 1), "–")
        XCTAssertEqual(NumberText.fixed(-.infinity, decimals: 0), "–")
        XCTAssertEqual(NumberText.fixed(1e15, decimals: 0), "–")
        XCTAssertEqual(NumberText.fixed(999_999_999_999_999, decimals: 0), "999999999999999")
        XCTAssertEqual(NumberText.fixed(1e14, decimals: 9), "–", "would overflow the integer conversion")
        XCTAssertEqual(NumberText.fixed(1.5, decimals: -3), "2", "negative decimals count as 0")
        XCTAssertEqual(NumberText.fixed(0.1234567891234, decimals: 20), "0.123456789", "at most 9 decimals")
    }

    /// Pure strings: the result contains only ASCII digits, an optional sign and "." — whatever the device locale.
    func testOutputIsLocaleIndependentASCIIDigits() {
        let allowed = Set("0123456789.+\u{2212}")
        for value in [0.0, 1234.5678, -98765.4321, 0.000123, 172, -0.05] {
            for decimals in 0...4 {
                for sign in [NumberText.SignDisplay.negativeOnly, .always] {
                    let text = NumberText.fixed(value, decimals: decimals, sign: sign)
                    XCTAssertTrue(text.allSatisfy(allowed.contains), text)
                    XCTAssertFalse(text.contains(","), text)
                    XCTAssertEqual(text.filter { $0 == "." }.count, decimals == 0 ? 0 : 1, text)
                }
            }
        }
    }

    // MARK: - Pace and speed

    /// Spec §2.1: Maya's goal is "sub-3 (4:15/km)"; the same speed is 6:50 per mile.
    func testPaceFromSpeed() {
        let speed = 1000.0 / 255
        XCTAssertEqual(UnitFormat.pace(metersPerSecond: speed, system: .metric), "4:15 /km")
        XCTAssertEqual(UnitFormat.pace(metersPerSecond: speed, system: .imperial), "6:50 /mi")
        XCTAssertEqual(UnitFormat.pace(metersPerSecond: 1000.0 / 215, system: .metric), "3:35 /km", "interval pace")
        XCTAssertEqual(UnitFormat.pace(metersPerSecond: 2.5, system: .metric), "6:40 /km")
        XCTAssertEqual(UnitFormat.pace(metersPerSecond: 3.3, system: .metric), "5:03 /km", "seconds are zero-padded")
        XCTAssertEqual(UnitFormat.pace(metersPerSecond: 3.3, system: .imperial), "8:08 /mi")
        XCTAssertEqual(UnitFormat.pace(metersPerSecond: 1000.0 / 600, system: .metric), "10:00 /km", "minutes are not padded or capped at 9")
    }

    func testPaceRoundsToTheNearestSecondAndCarriesIntoMinutes() {
        XCTAssertEqual(UnitFormat.pace(metersPerSecond: 1000.0 / 239.6, system: .metric), "4:00 /km", "239.6 s rounds up to 240 s, not 3:60")
        XCTAssertEqual(UnitFormat.pace(metersPerSecond: 1000.0 / 239.4, system: .metric), "3:59 /km")
        XCTAssertEqual(UnitFormat.pace(metersPerSecond: 1000.0 / 59.5, system: .metric), "1:00 /km")
    }

    func testPaceWithoutAUsableSpeedShowsAPlaceholder() {
        for speed in [0, -2.5, Double.nan, Double.infinity] {
            XCTAssertEqual(UnitFormat.pace(metersPerSecond: speed, system: .metric), "– /km", "\(speed)")
            XCTAssertEqual(UnitFormat.pace(metersPerSecond: speed, system: .imperial), "– /mi", "\(speed)")
        }
        XCTAssertEqual(UnitFormat.pace(metersPerSecond: 1000.0 / 6000, system: .metric), "– /km", "100 min/km or slower")
        XCTAssertEqual(UnitFormat.pace(metersPerSecond: 1000.0 / 5999, system: .metric), "99:59 /km")
    }

    func testSpeed() {
        XCTAssertEqual(UnitFormat.speed(metersPerSecond: 1000.0 / 255, system: .metric), "14.1 km/h")
        XCTAssertEqual(UnitFormat.speed(metersPerSecond: 1000.0 / 255, system: .imperial), "8.8 mph")
        XCTAssertEqual(UnitFormat.speed(metersPerSecond: 0, system: .metric), "0.0 km/h")
        XCTAssertEqual(UnitFormat.speed(metersPerSecond: .nan, system: .imperial), "– mph")
        XCTAssertEqual(UnitFormat.value(3.9216, unit: .metersPerSecond), "3.92 m/s")
        XCTAssertEqual(UnitFormat.value(3.9216, unit: .metersPerSecond, system: .imperial), "3.92 m/s", "m/s is not converted; use pace or speed")
    }

    // MARK: - Lengths

    func testLengthsAndDistances() {
        XCTAssertEqual(UnitFormat.length(centimeters: 8.44, system: .metric), "8.4 cm")
        XCTAssertEqual(UnitFormat.length(centimeters: 8.44, system: .imperial), "3.3 in")
        XCTAssertEqual(UnitFormat.length(centimeters: 112.4, system: .metric, decimals: 0), "112 cm")
        XCTAssertEqual(UnitFormat.length(centimeters: 112.4, system: .imperial, decimals: 0), "44 in")
        XCTAssertEqual(UnitFormat.distance(meters: 2.5, system: .metric), "2.5 m")
        XCTAssertEqual(UnitFormat.distance(meters: 2.5, system: .imperial), "8.2 ft")
        XCTAssertEqual(UnitFormat.distance(kilometers: 21.0975, system: .metric), "21.1 km")
        XCTAssertEqual(UnitFormat.distance(kilometers: 21.0975, system: .imperial), "13.1 mi")
        XCTAssertEqual(UnitFormat.distance(kilometers: 42.195, system: .imperial, decimals: 2), "26.22 mi")
    }

    func testHeight() {
        XCTAssertEqual(UnitFormat.height(centimeters: 170, system: .metric), "170 cm")
        XCTAssertEqual(UnitFormat.height(centimeters: 170, system: .imperial), "5 ft 7 in")
        XCTAssertEqual(UnitFormat.height(centimeters: 182.88, system: .imperial), "6 ft 0 in")
        XCTAssertEqual(UnitFormat.height(centimeters: 182, system: .imperial), "6 ft 0 in", "71.65 in rounds to 72, shown as 6 ft 0 in — never 5 ft 12 in")
        XCTAssertEqual(UnitFormat.height(centimeters: 152.4, system: .imperial), "5 ft 0 in")
        XCTAssertEqual(UnitFormat.height(centimeters: .nan, system: .imperial), "–")
        XCTAssertEqual(UnitFormat.height(centimeters: -5, system: .imperial), "–")
        XCTAssertEqual(UnitFormat.height(centimeters: .nan, system: .metric), "– cm")
    }

    func testPercentLegLength() {
        XCTAssertEqual(UnitFormat.percentLegLength(18.4), "18% leg length")
        XCTAssertEqual(UnitFormat.percentLegLength(18.44, decimals: 1), "18.4% leg length")
        XCTAssertEqual(UnitFormat.percentLegLength(centimeters: 18, legLengthCentimeters: 90.1), "20% leg length")
        XCTAssertEqual(UnitFormat.percentLegLength(centimeters: 18, legLengthCentimeters: 90.1, decimals: 1), "20.0% leg length")
        XCTAssertNil(UnitFormat.percentLegLength(centimeters: 18, legLengthCentimeters: nil), "unknown leg length: hide, do not guess")
        XCTAssertNil(UnitFormat.percentLegLength(centimeters: 18, legLengthCentimeters: 0))
        XCTAssertEqual(UnitFormat.value(18.4, unit: .percentLegLength), "18% leg length")
    }

    // MARK: - Values and signed deltas per MetricUnit

    func testValuePerUnitUsesSensibleRounding() {
        XCTAssertEqual(UnitFormat.value(172.4, unit: .stepsPerMinute), "172 spm")
        XCTAssertEqual(UnitFormat.value(12.46, unit: .degrees), "12.5°")
        XCTAssertEqual(UnitFormat.value(-1.6, unit: .degrees), "−1.6°")
        XCTAssertEqual(UnitFormat.value(8.44, unit: .centimeters), "8.4 cm")
        XCTAssertEqual(UnitFormat.value(8.44, unit: .centimeters, system: .imperial), "3.3 in")
        XCTAssertEqual(UnitFormat.value(237.6, unit: .milliseconds), "238 ms")
        XCTAssertEqual(UnitFormat.value(7.94, unit: .percent), "7.9%")
        XCTAssertEqual(UnitFormat.value(264.5, unit: .watts), "265 W")
        XCTAssertEqual(UnitFormat.value(151.2, unit: .beatsPerMinute), "151 bpm")
        XCTAssertEqual(UnitFormat.value(172.44, unit: .stepsPerMinute, decimals: 1), "172.4 spm", "explicit decimals win")
        XCTAssertEqual(UnitFormat.value(.nan, unit: .milliseconds), "– ms")
    }

    /// Task examples: "+14 ms", "−2.5°" with a real minus sign U+2212.
    func testSignedDeltas() {
        XCTAssertEqual(UnitFormat.signedDelta(14, unit: .milliseconds), "+14 ms")
        XCTAssertEqual(UnitFormat.signedDelta(-2.5, unit: .degrees), "−2.5°")
        XCTAssertEqual(UnitFormat.signedDelta(-2.5, unit: .degrees), "\u{2212}2.5°")
        XCTAssertEqual(UnitFormat.signedDelta(6.2, unit: .milliseconds), "+6 ms")
        XCTAssertEqual(UnitFormat.signedDelta(0.62, unit: .centimeters), "+0.6 cm")
        XCTAssertEqual(UnitFormat.signedDelta(-1.27, unit: .centimeters, system: .imperial), "−0.5 in")
        XCTAssertEqual(UnitFormat.signedDelta(3, unit: .stepsPerMinute), "+3 spm")
        XCTAssertEqual(UnitFormat.signedDelta(-3.2, unit: .percentLegLength), "−3% leg length")
        XCTAssertEqual(UnitFormat.signedDelta(1.25, unit: .percent), "+1.3%")
        XCTAssertEqual(UnitFormat.signedDelta(-0.07, unit: .metersPerSecond), "−0.07 m/s")
        XCTAssertEqual(UnitFormat.signedDelta(0.3, unit: .milliseconds), "0 ms", "a change that rounds to zero has no sign")
        XCTAssertEqual(UnitFormat.signedDelta(-0.04, unit: .degrees), "0.0°")
        XCTAssertEqual(UnitFormat.signedDelta(2.46, unit: .degrees, decimals: 0), "+2°")
    }

    func testAnglesInBothConventions() {
        XCTAssertEqual(UnitFormat.angle(flexionDegrees: 15, convention: .flexion), "15.0°")
        XCTAssertEqual(UnitFormat.angle(flexionDegrees: 15, convention: .included), "165.0°")
        XCTAssertEqual(UnitFormat.angle(flexionDegrees: 42.46, convention: .included, decimals: 0), "138°")
        XCTAssertEqual(UnitFormat.angleDelta(flexionDelta: 2.5, convention: .flexion), "+2.5°")
        XCTAssertEqual(UnitFormat.angleDelta(flexionDelta: 2.5, convention: .included), "−2.5°", "more flexion is a smaller included angle")
        XCTAssertEqual(UnitFormat.angleDelta(flexionDelta: -3, convention: .included), "+3.0°")
    }

    // MARK: - MetricUnit display metadata

    func testDisplayDecimalsPerUnit() {
        let expected: [MetricUnit: Int] = [
            .stepsPerMinute: 0, .percentLegLength: 0, .centimeters: 1, .degrees: 1, .milliseconds: 0,
            .percent: 1, .metersPerSecond: 2, .watts: 0, .beatsPerMinute: 0,
        ]
        XCTAssertEqual(Set(expected.keys), Set(MetricUnit.allCases), "every unit is covered")
        for unit in MetricUnit.allCases {
            XCTAssertEqual(unit.displayDecimals, expected[unit], "\(unit)")
        }
    }

    /// `MetricID.unitSymbol` is the single source of user-facing unit names; the formatter must agree with it.
    func testUnitSymbolsAgreeWithMetricID() {
        for metric in MetricID.allCases {
            XCTAssertEqual(metric.unit.symbol, metric.unitSymbol, metric.rawValue)
            let text = UnitFormat.value(12, unit: metric.unit, decimals: 0)
            XCTAssertTrue(text.hasSuffix(metric.unitSymbol), text)
            XCTAssertEqual(text, metric.unit.separatesSymbolWithSpace ? "12 \(metric.unitSymbol)" : "12\(metric.unitSymbol)")
        }
        XCTAssertFalse(MetricUnit.degrees.separatesSymbolWithSpace)
        XCTAssertFalse(MetricUnit.percent.separatesSymbolWithSpace)
        XCTAssertTrue(MetricUnit.milliseconds.separatesSymbolWithSpace)
    }

    /// Copy rules (contract A.11): every string these formatters can emit is linted.
    func testFormattedStringsPassTheCopyLint() {
        var strings = [String]()
        for unit in MetricUnit.allCases {
            for system in UnitSystem.allCases {
                strings.append(UnitFormat.value(12.34, unit: unit, system: system))
                strings.append(UnitFormat.signedDelta(-12.34, unit: unit, system: system))
            }
            strings.append(unit.symbol)
        }
        for system in UnitSystem.allCases {
            strings.append(UnitFormat.pace(metersPerSecond: 3.9, system: system))
            strings.append(UnitFormat.pace(metersPerSecond: 0, system: system))
            strings.append(UnitFormat.speed(metersPerSecond: 3.9, system: system))
            strings.append(UnitFormat.length(centimeters: 8, system: system))
            strings.append(UnitFormat.distance(meters: 2, system: system))
            strings.append(UnitFormat.distance(kilometers: 10, system: system))
            strings.append(UnitFormat.height(centimeters: 170, system: system))
        }
        strings.append(UnitFormat.percentLegLength(20))
        strings.append(UnitFormat.angle(flexionDegrees: 15, convention: .included))
        strings.append(UnitFormat.angleDelta(flexionDelta: 2, convention: .included))
        for text in strings {
            XCTAssertEqual(CopySafety.violations(in: text), [], text)
            XCTAssertFalse(text.contains("-"), "ASCII hyphen-minus in \(text)")
        }
    }
}
