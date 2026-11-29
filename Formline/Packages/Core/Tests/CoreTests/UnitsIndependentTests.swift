import XCTest
@testable import Core

/// Review tests for Core/Units: locale independence (static scan and behaviour), number formatting against the C
/// library, and exhaustive sweeps of the pace and height formats.
final class UnitsIndependentTests: XCTestCase {
    // MARK: - Locale independence

    /// Contract B5: the formatters are "`MeasurementFormatter`-free pure formatters". Nothing in Core/Units may
    /// touch an API whose output follows the device locale — checked on the source text itself, comments removed.
    func testUnitsSourcesUseNoLocaleDependentAPI() throws {
        let units = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/Core/Units")
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: units.path), !files.isEmpty else {
            throw XCTSkip("Core/Units sources are not available where the tests run")
        }
        let banned = ["NumberFormatter", "MeasurementFormatter", "DateComponentsFormatter", "DateFormatter", "ByteCountFormatter",
                      "String(format", "localizedStringWithFormat", ".formatted(", "FormatStyle", "Locale", "localized", "Measurement<",
                      "description(with", "NSNumber", "String(describing", "\\(value)", "\"\\(speed"]
        var scanned = 0
        for file in files where file.hasSuffix(".swift") {
            let text = try String(contentsOf: units.appendingPathComponent(file), encoding: .utf8)
            let code = text.split(separator: "\n", omittingEmptySubsequences: false)
                .map { line -> Substring in
                    guard let comment = line.range(of: "//") else { return line }
                    return line[..<comment.lowerBound]
                }
                .joined(separator: "\n")
            for token in banned {
                XCTAssertFalse(code.contains(token), "\(file) uses \(token)")
            }
            scanned += 1
        }
        XCTAssertGreaterThanOrEqual(scanned, 5, "NumberText, UnitFormat, UnitConversion and the two extensions")
    }

    /// Every character any formatter can emit comes from a fixed English/ASCII repertoire plus the three typographic
    /// signs it documents (U+2212 minus, U+2013 placeholder, U+00B0 degree). No digit shapes, separators or unit
    /// names can vary with the device settings because none are looked up.
    func testEveryFormatterEmitsOnlyTheDocumentedCharacters() {
        let allowed = Set("0123456789.+:/% abcdefghijklmnopqrstuvwxyzW\u{2212}\u{2013}\u{00B0}")
        let numbers: [Double] = [0, 0.004, 1, -1, 12.345, -98.76, 172, 1234567.891, -0.0, 1e12, .nan, .infinity, -.infinity, 1e300]
        var outputs = [String]()
        for number in numbers {
            for system in UnitSystem.allCases {
                for unit in MetricUnit.allCases {
                    outputs.append(UnitFormat.value(number, unit: unit, system: system))
                    outputs.append(UnitFormat.signedDelta(number, unit: unit, system: system))
                }
                outputs.append(UnitFormat.pace(metersPerSecond: number, system: system))
                outputs.append(UnitFormat.speed(metersPerSecond: number, system: system))
                outputs.append(UnitFormat.length(centimeters: number, system: system))
                outputs.append(UnitFormat.distance(meters: number, system: system))
                outputs.append(UnitFormat.distance(kilometers: number, system: system))
                outputs.append(UnitFormat.height(centimeters: number, system: system))
            }
            for convention in AngleConvention.allCases {
                outputs.append(UnitFormat.angle(flexionDegrees: number, convention: convention))
                outputs.append(UnitFormat.angleDelta(flexionDelta: number, convention: convention))
            }
            outputs.append(UnitFormat.percentLegLength(number))
            outputs.append(UnitFormat.percentLegLength(centimeters: number, legLengthCentimeters: 90) ?? "")
        }
        XCTAssertGreaterThan(outputs.count, 700)
        for text in outputs {
            XCTAssertTrue(text.allSatisfy(allowed.contains), "unexpected character in \"\(text)\"")
            XCTAssertFalse(text.contains("nan") || text.contains("inf"), text)
            XCTAssertEqual(CopySafety.violations(in: text), [], text)
        }
    }

    // MARK: - NumberText against the C library

    /// `printf("%.*f")` rounds the exact binary value; `NumberText.fixed` rounds the scaled double. Away from
    /// decimal ties the two must print the same digits. 4000 seeded values, magnitudes 1e-3 … 1e6, 0–6 decimals.
    func testFixedAgreesWithPrintfAwayFromTies() {
        var generator = SeededGenerator(seed: 1234)
        var compared = 0
        for _ in 0..<4000 {
            let magnitude = pow(10, -3 + 9 * generator.nextUniform())
            let value = (generator.nextUniform() < 0.5 ? -1 : 1) * magnitude * (0.1 + generator.nextUniform())
            let decimals = Int(RandomSampling.uniformIndex(below: 7, using: &generator))
            let scaled = abs(value) * pow(10, Double(decimals))
            let fraction = scaled - scaled.rounded(.down)
            guard abs(fraction - 0.5) > 1e-6 else { continue }                    // a tie: the two rules may differ
            var expected = String(format: "%.\(decimals)f", abs(value))
            let roundsToZero = !expected.contains { $0 != "0" && $0 != "." }
            if value < 0 && !roundsToZero { expected = "\u{2212}" + expected }
            XCTAssertEqual(NumberText.fixed(value, decimals: decimals), expected, "\(value) with \(decimals) decimals")
            let signed = NumberText.fixed(value, decimals: decimals, sign: .always)
            XCTAssertEqual(signed, value > 0 && !roundsToZero ? "+" + expected : expected)
            compared += 1
        }
        XCTAssertGreaterThan(compared, 3900)
    }

    /// Reading the text back gives the value to within half a unit in the last place shown.
    func testFixedRoundTripsWithinHalfAUnitInTheLastPlace() throws {
        var generator = SeededGenerator(seed: 1235)
        for _ in 0..<2000 {
            let value = generator.nextGaussian(mean: 0, standardDeviation: 500)
            let decimals = Int(RandomSampling.uniformIndex(below: 5, using: &generator))
            let text = NumberText.fixed(value, decimals: decimals).replacingOccurrences(of: "\u{2212}", with: "-")
            let parsed = try XCTUnwrap(Double(text), text)
            XCTAssertLessThanOrEqual(abs(parsed - value), 0.5 * pow(10, -Double(decimals)) * (1 + 1e-9), "\(value) → \(text)")
        }
    }

    // MARK: - Pace, exhaustively

    /// Every whole-second pace from 2:00 to 20:00 per kilometre and per mile prints as that pace.
    func testPaceForEveryWholeSecond() {
        for seconds in 120...1200 {
            let expected = "\(seconds / 60):" + (seconds % 60 < 10 ? "0" : "") + "\(seconds % 60)"
            XCTAssertEqual(UnitFormat.pace(metersPerSecond: 1000 / Double(seconds), system: .metric), expected + " /km")
            XCTAssertEqual(UnitFormat.pace(metersPerSecond: 1609.344 / Double(seconds), system: .imperial), expected + " /mi")
            // The numeric round trip that a pace entry field needs.
            let speed = UnitConversion.metersPerSecond(paceSeconds: Double(seconds), system: .imperial) ?? .nan
            XCTAssertEqual(UnitConversion.paceSeconds(metersPerSecond: speed, system: .imperial) ?? .nan, Double(seconds), accuracy: 1e-9)
        }
        // A marathon in exactly three hours is 42 195 m / 10 800 s = 3.9069 m/s = 255.96 s/km → 4:16 /km, 6:52 /mi.
        XCTAssertEqual(UnitFormat.pace(metersPerSecond: 42_195.0 / 10_800, system: .metric), "4:16 /km")
        XCTAssertEqual(UnitFormat.pace(metersPerSecond: 42_195.0 / 10_800, system: .imperial), "6:52 /mi")
        // Seconds never read "60": a pace a hair under a whole minute rolls over.
        for minutes in 3...9 {
            let text = UnitFormat.pace(metersPerSecond: 1000 / (Double(minutes) * 60 - 0.4), system: .metric)
            XCTAssertEqual(text, "\(minutes):00 /km")
        }
    }

    /// Every whole inch from 4 ft 0 in to 7 ft 0 in: feet and inches never show "12 in".
    func testHeightForEveryWholeInch() {
        for inches in 48...84 {
            let centimeters = Double(inches) * 2.54
            XCTAssertEqual(UnitFormat.height(centimeters: centimeters, system: .imperial), "\(inches / 12) ft \(inches % 12) in")
            XCTAssertEqual(UnitFormat.height(centimeters: centimeters + 1.2, system: .imperial), "\(inches / 12) ft \(inches % 12) in", "+0.47 in")
            XCTAssertEqual(UnitConversion.inches(fromCentimeters: centimeters), Double(inches), accuracy: 1e-12)
        }
    }

    // MARK: - Conversions and conventions

    func testConversionFactorsAreTheLegalDefinitions() {
        // 1 mi = 5280 ft = 63 360 in of exactly 2.54 cm.
        XCTAssertEqual(UnitConversion.metersPerMile, 63_360 * 2.54 / 100, accuracy: 1e-9)
        XCTAssertEqual(UnitConversion.metersPerFoot, 12 * 2.54 / 100, accuracy: 1e-15)
        XCTAssertEqual(UnitConversion.kilometers(fromMiles: 26.21875), 42.194988, accuracy: 1e-6)      // 26 mi 385 yd
        XCTAssertEqual(UnitConversion.milesPerHour(fromMetersPerSecond: 4.4704), 10, accuracy: 1e-12)  // 10 mph, exact
        XCTAssertEqual(UnitConversion.kilometersPerHour(fromMetersPerSecond: 5), 18, accuracy: 1e-12)
        XCTAssertEqual(UnitConversion.feet(fromMeters: 3.048), 10, accuracy: 1e-12)
        // §4.1: leg length = 0.53 × height → an 18 cm landing distance for a 170 cm runner is 20 %LL.
        let legLength = RunnerProfile(heightCm: 170).legLengthCm ?? .nan
        XCTAssertEqual(UnitConversion.percentOfLegLength(centimeters: 18.02, legLengthCentimeters: legLength) ?? .nan, 20, accuracy: 1e-9)
        XCTAssertEqual(UnitFormat.percentLegLength(centimeters: 18.02, legLengthCentimeters: legLength), "20% leg length")
    }

    /// §4.1 "A setting switches to the included angle (180° = straight)". Whatever the convention, a value sits
    /// inside its band exactly when the displayed value sits inside the displayed band, and "more bend" keeps its
    /// meaning: a positive flexion change is shown as a rise in flexion or an equal fall of the included angle.
    func testAngleConventionPreservesBandMembershipAndTheMeaningOfAChange() {
        let band = ValueInterval(lower: 10, upper: 25)                    // S4 band in flexion degrees
        XCTAssertEqual(AngleConvention.included.displayInterval(flexion: band), ValueInterval(lower: 155, upper: 170))
        XCTAssertEqual(AngleConvention.included.displayValue(flexionDegrees: 0), 180, "straight is 180° included")
        for convention in AngleConvention.allCases {
            let shownBand = convention.displayInterval(flexion: band)
            XCTAssertEqual(shownBand.width, band.width)
            for flexion in stride(from: -5.0, through: 60, by: 0.5) {
                let shown = convention.displayValue(flexionDegrees: flexion)
                XCTAssertEqual(shownBand.contains(shown), band.contains(flexion), "\(flexion)° in \(convention)")
                XCTAssertEqual(convention.flexionDegrees(displayValue: shown), flexion, accuracy: 1e-12)
                for delta in [-4.0, 0, 2.5] {
                    let after = convention.displayValue(flexionDegrees: flexion + delta)
                    XCTAssertEqual(after - shown, convention.displayDelta(flexionDelta: delta), accuracy: 1e-12)
                }
            }
        }
        XCTAssertEqual(UnitFormat.angle(flexionDegrees: 0, convention: .included, decimals: 0), "180°")
        XCTAssertEqual(MetricID.allCases.filter(\.followsAngleConvention).map(\.rawValue).sorted(), ["R2.left", "R2.right", "S4", "S5"])
        XCTAssertTrue(MetricID.allCases.filter(\.followsAngleConvention).allSatisfy { $0.unit == .degrees })
    }
}
