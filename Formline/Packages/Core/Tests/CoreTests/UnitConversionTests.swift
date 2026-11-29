import XCTest
@testable import Core

final class UnitConversionTests: XCTestCase {
    private let tolerance = 1e-12

    func testLengthConversionsUseTheExactDefinitions() {
        XCTAssertEqual(UnitConversion.inches(fromCentimeters: 2.54), 1, accuracy: tolerance)
        XCTAssertEqual(UnitConversion.centimeters(fromInches: 10), 25.4, accuracy: tolerance)
        XCTAssertEqual(UnitConversion.feet(fromMeters: 0.3048), 1, accuracy: tolerance)
        XCTAssertEqual(UnitConversion.meters(fromFeet: 10), 3.048, accuracy: tolerance)
        XCTAssertEqual(UnitConversion.miles(fromKilometers: 1.609344), 1, accuracy: tolerance)
        XCTAssertEqual(UnitConversion.kilometers(fromMiles: 26.21875), 42.195, accuracy: 1e-3, "a marathon")
        XCTAssertEqual(UnitConversion.miles(fromKilometers: 21.0975), 13.1094, accuracy: 1e-4, "a half marathon")
        XCTAssertEqual(UnitConversion.metersPerFoot * 5280, UnitConversion.metersPerMile, accuracy: 1e-9)
        XCTAssertEqual(UnitConversion.centimetersPerInch * UnitConversion.inchesPerFoot / 100, UnitConversion.metersPerFoot, accuracy: tolerance)
    }

    func testConversionsRoundTrip() {
        for value in [-3.5, 0, 0.01, 8.4, 172.3, 42_195] {
            XCTAssertEqual(UnitConversion.centimeters(fromInches: UnitConversion.inches(fromCentimeters: value)), value, accuracy: 1e-9)
            XCTAssertEqual(UnitConversion.meters(fromFeet: UnitConversion.feet(fromMeters: value)), value, accuracy: 1e-9)
            XCTAssertEqual(UnitConversion.kilometers(fromMiles: UnitConversion.miles(fromKilometers: value)), value, accuracy: 1e-9)
            XCTAssertEqual(UnitConversion.metersPerSecond(fromKilometersPerHour: UnitConversion.kilometersPerHour(fromMetersPerSecond: value)), value, accuracy: 1e-9)
            XCTAssertEqual(UnitConversion.metersPerSecond(fromMilesPerHour: UnitConversion.milesPerHour(fromMetersPerSecond: value)), value, accuracy: 1e-9)
        }
    }

    func testSpeedConversions() {
        XCTAssertEqual(UnitConversion.kilometersPerHour(fromMetersPerSecond: 10), 36, accuracy: tolerance)
        XCTAssertEqual(UnitConversion.metersPerSecond(fromKilometersPerHour: 12), 10.0 / 3, accuracy: tolerance)
        XCTAssertEqual(UnitConversion.milesPerHour(fromMetersPerSecond: 4.4704), 10, accuracy: 1e-9)
    }

    /// Maya's goal pace (spec §2.1): sub-3 marathon = 4:15 /km = 255 s/km, which is 6:50 /mi.
    func testPaceSeconds() throws {
        let speed = 1000.0 / 255
        XCTAssertEqual(try XCTUnwrap(UnitConversion.paceSeconds(metersPerSecond: speed, system: .metric)), 255, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(UnitConversion.paceSeconds(metersPerSecond: speed, system: .imperial)), 410.38272, accuracy: 1e-5)
        XCTAssertEqual(try XCTUnwrap(UnitConversion.metersPerSecond(paceSeconds: 255, system: .metric)), speed, accuracy: tolerance)
        XCTAssertEqual(try XCTUnwrap(UnitConversion.metersPerSecond(paceSeconds: 410.38272, system: .imperial)), speed, accuracy: 1e-9)
        for bad in [0, -1, Double.nan, Double.infinity] {
            XCTAssertNil(UnitConversion.paceSeconds(metersPerSecond: bad, system: .metric), "\(bad)")
            XCTAssertNil(UnitConversion.metersPerSecond(paceSeconds: bad, system: .imperial), "\(bad)")
        }
    }

    /// §4.1 "Distances. Always also shown as % leg length (%LL)."
    func testPercentOfLegLength() throws {
        // 170 cm runner → leg length 0.53 × 170 = 90.1 cm; an 18 cm landing distance is 19.98 %LL.
        let legLength = try XCTUnwrap(RunnerProfile(heightCm: 170).legLengthCm)
        XCTAssertEqual(try XCTUnwrap(UnitConversion.percentOfLegLength(centimeters: 18, legLengthCentimeters: legLength)), 19.977802441731410, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(UnitConversion.percentOfLegLength(centimeters: 45, legLengthCentimeters: 90)), 50, accuracy: tolerance)
        XCTAssertEqual(try XCTUnwrap(UnitConversion.percentOfLegLength(centimeters: -9, legLengthCentimeters: 90)), -10, accuracy: tolerance)
        XCTAssertEqual(try XCTUnwrap(UnitConversion.centimeters(fromPercentOfLegLength: 25, legLengthCentimeters: 90)), 22.5, accuracy: tolerance)
        let roundTrip = try XCTUnwrap(UnitConversion.centimeters(fromPercentOfLegLength: 19.977802441731410, legLengthCentimeters: legLength))
        XCTAssertEqual(roundTrip, 18, accuracy: 1e-9)
        for bad in [0, -90, Double.nan, Double.infinity] {
            XCTAssertNil(UnitConversion.percentOfLegLength(centimeters: 18, legLengthCentimeters: bad), "\(bad)")
            XCTAssertNil(UnitConversion.centimeters(fromPercentOfLegLength: 20, legLengthCentimeters: bad), "\(bad)")
        }
        XCTAssertNil(UnitConversion.percentOfLegLength(centimeters: .nan, legLengthCentimeters: 90))
    }

    // MARK: - AngleConvention (§4.1: "Display flexion (0° = straight). A setting switches to the included angle (180° = straight).")

    func testIncludedAngleIs180MinusFlexion() {
        XCTAssertEqual(AngleConvention.flexion.displayValue(flexionDegrees: 15), 15)
        XCTAssertEqual(AngleConvention.included.displayValue(flexionDegrees: 15), 165)
        XCTAssertEqual(AngleConvention.included.displayValue(flexionDegrees: 0), 180, "straight")
        XCTAssertEqual(AngleConvention.included.displayValue(flexionDegrees: 42.5), 137.5)
        XCTAssertEqual(AngleConvention.included.displayValue(flexionDegrees: -3), 183, "hyperextension")
    }

    func testAngleConversionIsItsOwnInverse() {
        for convention in AngleConvention.allCases {
            for flexion in [-5.0, 0, 12.5, 90, 180] {
                let shown = convention.displayValue(flexionDegrees: flexion)
                XCTAssertEqual(convention.flexionDegrees(displayValue: shown), flexion, accuracy: tolerance)
            }
        }
    }

    func testDeltaKeepsMagnitudeAndFlipsSignForIncluded() {
        XCTAssertEqual(AngleConvention.flexion.displayDelta(flexionDelta: 3), 3)
        XCTAssertEqual(AngleConvention.included.displayDelta(flexionDelta: 3), -3)
        XCTAssertEqual(AngleConvention.included.displayDelta(flexionDelta: -2.5), 2.5)
        // Consistent with converting both ends: (180 − 18) − (180 − 15) = −3.
        let before = AngleConvention.included.displayValue(flexionDegrees: 15)
        let after = AngleConvention.included.displayValue(flexionDegrees: 18)
        XCTAssertEqual(after - before, AngleConvention.included.displayDelta(flexionDelta: 3))
    }

    func testBandEndsSwapForIncluded() {
        let band = ValueInterval(lower: 10, upper: 25)                   // S4 knee flexion at landing
        XCTAssertEqual(AngleConvention.flexion.displayInterval(flexion: band), band)
        let included = AngleConvention.included.displayInterval(flexion: band)
        XCTAssertEqual(included, ValueInterval(lower: 155, upper: 170))
        XCTAssertEqual(included.width, band.width)
        XCTAssertTrue(included.contains(AngleConvention.included.displayValue(flexionDegrees: 12)))
        XCTAssertFalse(included.contains(AngleConvention.included.displayValue(flexionDegrees: 30)))
    }

    func testOnlyJointBendMetricsFollowTheConvention() {
        let following = Set(MetricID.allCases.filter(\.followsAngleConvention))
        XCTAssertEqual(following, [.kneeFlexionAtIC, .peakStanceKneeFlexion, .kneeFrontalAngleLeft, .kneeFrontalAngleRight])
        XCTAssertTrue(following.allSatisfy { $0.unit == .degrees })
        // Tilts against gravity have no "straight = 180°" reading.
        for metric in [MetricID.shankAngleAtIC, .trunkLean, .footStrikeAngle, .hipExtensionAtTO, .pelvicDropLeft, .elbowRange] {
            XCTAssertFalse(metric.followsAngleConvention, metric.rawValue)
        }
    }
}
