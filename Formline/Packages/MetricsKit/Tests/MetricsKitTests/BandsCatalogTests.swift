import Core
import Foundation
import FormlineResources
import XCTest
@testable import MetricsKit

final class BandsCatalogTests: XCTestCase {
    private func assertBand(_ band: AppliedBand?, _ lower: Double, _ upper: Double, accuracy: Double = 1e-9,
                            file: StaticString = #filePath, line: UInt = #line) {
        guard let band else {
            XCTFail("no band", file: file, line: line)
            return
        }
        XCTAssertEqual(band.primary.lower, lower, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(band.primary.upper, upper, accuracy: accuracy, file: file, line: line)
    }

    // MARK: - The real file

    func testRealBandsFileDecodesAndValidates() throws {
        let catalog = try Fixtures.catalog()
        XCTAssertGreaterThanOrEqual(catalog.version, 1)
        XCTAssertEqual(catalog.defaultSpeedMetersPerSecond, 3.3)
        for metric in BandsCatalog.requiredMetrics {
            XCTAssertNotNil(catalog.entry(for: metric), "no row for \(metric.rawValue)")
        }
        // Watch metrics have no row: their bands are the runner's own history (HealthKitBridge).
        for metric in MetricID.watchMetrics { XCTAssertNil(catalog.entry(for: metric)) }
    }

    func testRealBandsFileSurvivesAnEncodeDecodeRoundTrip() throws {
        let catalog = try Fixtures.catalog()
        let again = try BandsCatalog.decode(JSONEncoder().encode(catalog))
        XCTAssertEqual(again, catalog)
    }

    /// Spec §4 seed table: 2.5 / 3.3 / 4.0 / 5.0 m/s → cadence and GCT bands, grade C.
    func testSeedSpeedTableIsExactlyTheSpecTable() throws {
        let table = try Fixtures.catalog().speedTable
        XCTAssertEqual(table.grades, [.c])
        XCTAssertEqual(table.rows.map(\.speed), [2.5, 3.3, 4.0, 5.0])
        XCTAssertEqual(table.rows.map(\.cadence.lower), [155, 162, 170, 178])
        XCTAssertEqual(table.rows.map(\.cadence.upper), [172, 180, 188, 196])
        XCTAssertEqual(table.rows.map(\.groundContactTime.lower), [260, 225, 200, 175])
        XCTAssertEqual(table.rows.map(\.groundContactTime.upper), [310, 275, 245, 215])
    }

    // MARK: - Interpolation and clamping

    /// "linearly interpolated, clamped at the ends": exact values at every knot.
    func testSpeedBandsAtEveryKnot() throws {
        let catalog = try Fixtures.catalog()
        let cadence: [(Double, Double, Double)] = [(2.5, 155, 172), (3.3, 162, 180), (4.0, 170, 188), (5.0, 178, 196)]
        for (speed, lower, upper) in cadence {
            assertBand(catalog.populationBand(for: .cadence, speed: speed), lower, upper)
        }
        let contact: [(Double, Double, Double)] = [(2.5, 260, 310), (3.3, 225, 275), (4.0, 200, 245), (5.0, 175, 215)]
        for (speed, lower, upper) in contact {
            assertBand(catalog.populationBand(for: .groundContactTime, speed: speed), lower, upper)
        }
    }

    /// Between knots each edge is interpolated linearly (checked at the midpoint and a quarter of every segment).
    func testSpeedBandsBetweenKnotsAreLinear() throws {
        let catalog = try Fixtures.catalog()
        // Midpoints.
        assertBand(catalog.populationBand(for: .cadence, speed: 2.9), 158.5, 176)
        assertBand(catalog.populationBand(for: .cadence, speed: 3.65), 166, 184)
        assertBand(catalog.populationBand(for: .cadence, speed: 4.5), 174, 192)
        assertBand(catalog.populationBand(for: .groundContactTime, speed: 2.9), 242.5, 292.5)
        assertBand(catalog.populationBand(for: .groundContactTime, speed: 3.65), 212.5, 260)
        assertBand(catalog.populationBand(for: .groundContactTime, speed: 4.5), 187.5, 230)
        // A quarter of the way from 3.3 to 4.0.
        assertBand(catalog.populationBand(for: .cadence, speed: 3.475), 164, 182)
        assertBand(catalog.populationBand(for: .groundContactTime, speed: 3.475), 218.75, 267.5)
        // Just either side of a knot the band is continuous.
        let below = try XCTUnwrap(catalog.populationBand(for: .cadence, speed: 3.3 - 1e-9))
        let above = try XCTUnwrap(catalog.populationBand(for: .cadence, speed: 3.3 + 1e-9))
        XCTAssertEqual(below.primary.lower, 162, accuracy: 1e-6)
        XCTAssertEqual(above.primary.upper, 180, accuracy: 1e-6)
    }

    /// "clamped at the ends": below 2.5 and above 5.0 m/s the end rows apply unchanged — never extrapolated.
    func testSpeedBandsAreClampedBeyondTheEnds() throws {
        let catalog = try Fixtures.catalog()
        for speed in [0.5, 1.0, 2.0, 2.4999] {
            assertBand(catalog.populationBand(for: .cadence, speed: speed), 155, 172)
            assertBand(catalog.populationBand(for: .groundContactTime, speed: speed), 260, 310)
        }
        for speed in [5.0001, 5.5, 7.0, 12.0] {
            assertBand(catalog.populationBand(for: .cadence, speed: speed), 178, 196)
            assertBand(catalog.populationBand(for: .groundContactTime, speed: speed), 175, 215)
        }
    }

    /// "If speed is unknown, use the 3.3 m/s row".
    func testUnknownSpeedUsesTheDefaultRow() throws {
        let catalog = try Fixtures.catalog()
        for speed in [nil, Double.nan, 0, -2] as [Double?] {
            assertBand(catalog.populationBand(for: .cadence, speed: speed), 162, 180)
            assertBand(catalog.populationBand(for: .groundContactTime, speed: speed), 225, 275)
            XCTAssertTrue(catalog.usesDefaultSpeedRow(for: .cadence, speed: speed))
        }
        XCTAssertFalse(catalog.usesDefaultSpeedRow(for: .cadence, speed: 3.3))
        XCTAssertFalse(catalog.usesDefaultSpeedRow(for: .footLandingDistance, speed: nil), "S2 is not speed-aware")
        XCTAssertTrue(catalog.isSpeedAware(.groundContactTime))
        XCTAssertFalse(catalog.isSpeedAware(.kneeFlexionAtIC))
    }

    // MARK: - The metric rows are the spec tables

    func testFixedBandsAndGradesAreTheSpecValues() throws {
        let catalog = try Fixtures.catalog()
        let expected: [(MetricID, Double, Double, [EvidenceGrade])] = [
            (.footLandingDistance, 10, 25, [.b, .c]), (.shankAngleAtIC, 0, 8, [.b, .c]), (.kneeFlexionAtIC, 10, 25, [.b, .c]),
            (.peakStanceKneeFlexion, 35, 50, [.b]), (.trunkLean, 3, 12, [.b]), (.verticalOscillation, 6, 10, [.c]),
            (.verticalRatio, 6, 10, [.c]), (.hipExtensionAtTO, 10, 25, [.c]), (.pelvicDropLeft, 2, 6, [.b]), (.pelvicDropRight, 2, 6, [.b]),
            (.symmetryFootLanding, -10, 10, [.c]), (.symmetryKneeFlexionAtIC, -10, 10, [.c]), (.symmetryGroundContactTime, -10, 10, [.c]),
        ]
        for (metric, lower, upper, grades) in expected {
            for speed in [nil, 2.5, 4.4] as [Double?] {
                let band = try XCTUnwrap(catalog.populationBand(for: metric, speed: speed), metric.rawValue)
                XCTAssertEqual(band.primary, ValueInterval(lower: lower, upper: upper), metric.rawValue)
                XCTAssertEqual(band.grades, grades, metric.rawValue)
                XCTAssertEqual(band.source, .population)
            }
        }
        XCTAssertEqual(catalog.populationBand(for: .cadence, speed: 3.3)?.grades, [.c])
        XCTAssertEqual(catalog.populationBand(for: .groundContactTime, speed: 3.3)?.grades, [.c])
    }

    /// Descriptive metrics have no band ("descriptive → not measured"); S9 is always typical.
    func testDescriptiveMetricsHaveNoBand() throws {
        let catalog = try Fixtures.catalog()
        for metric in [MetricID.dutyFactor, .footStrikeAngle, .speed, .stepLength, .neckFlexion, .elbowRange,
                       .kneeFrontalAngleLeft, .kneeFrontalAngleRight, .stepWidth, .armCrossover] {
            XCTAssertNil(catalog.populationBand(for: metric, speed: 3.3), metric.rawValue)
        }
        XCTAssertEqual(catalog.statusPolicy(for: .footStrikeAngle), .alwaysTypical)
        XCTAssertEqual(catalog.statusPolicy(for: .speed), .descriptive)
        XCTAssertEqual(catalog.statusPolicy(for: .stepLength), .descriptive)
        XCTAssertEqual(catalog.statusPolicy(for: .cadence), .band)
        XCTAssertEqual(catalog.statusPolicy(for: .symmetryFootLanding), .watchOnly)
        XCTAssertEqual(catalog.entry(for: .footStrikeAngle)?.grades, [.a])
    }

    /// Annotation thresholds: S2 > 30 %LL flagged, S3 > 12° reaching, S4 < 8° stiff; S6 backward → watch.
    func testAnnotationThresholdsAndStatusPolicies() throws {
        let catalog = try Fixtures.catalog()
        XCTAssertEqual(catalog.annotationRules(for: .footLandingDistance), [AnnotationRule(annotation: .flaggedOverstride, when: .above, threshold: 30)])
        XCTAssertEqual(catalog.annotationRules(for: .shankAngleAtIC), [AnnotationRule(annotation: .reaching, when: .above, threshold: 12)])
        XCTAssertEqual(catalog.annotationRules(for: .kneeFlexionAtIC), [AnnotationRule(annotation: .stiffLanding, when: .below, threshold: 8)])
        XCTAssertEqual(catalog.annotationRules(for: .trunkLean), [AnnotationRule(annotation: .backwardLean, when: .below, threshold: 0)])
        XCTAssertEqual(catalog.statusOverrides(for: .trunkLean), [StatusOverride(when: .below, threshold: 0, status: .watch)])
        XCTAssertEqual(catalog.footStrikeThresholds, FootStrikeThresholds(rearfootAbove: 8, forefootBelow: -1.6))
        XCTAssertEqual(catalog.statusOverrides(for: .elbowRange), [StatusOverride(when: .below, threshold: 20, status: .watch)])
    }

    /// MDC priors from the tables; S8: 8 ms at 240 fps, 12 ms at 120 fps.
    func testMinimumDetectableChangePriors() throws {
        let catalog = try Fixtures.catalog()
        let expected: [(MetricID, Double)] = [
            (.cadence, 3), (.footLandingDistance, 3), (.shankAngleAtIC, 2.5), (.kneeFlexionAtIC, 3), (.peakStanceKneeFlexion, 3.5),
            (.trunkLean, 2), (.verticalOscillation, 0.8), (.footStrikeAngle, 3), (.hipExtensionAtTO, 4), (.stepLength, 4),
            (.symmetryFootLanding, 4), (.symmetryKneeFlexionAtIC, 4), (.symmetryGroundContactTime, 4),
            (.pelvicDropLeft, 2), (.pelvicDropRight, 2), (.kneeFrontalAngleLeft, 3), (.kneeFrontalAngleRight, 3), (.stepWidth, 2),
        ]
        for (metric, mdc) in expected {
            for tier in FPSTier.allCases {
                XCTAssertEqual(catalog.minimumDetectableChange(for: metric, fpsTier: tier), mdc, "\(metric.rawValue) \(tier)")
            }
        }
        XCTAssertEqual(catalog.minimumDetectableChange(for: .groundContactTime, fpsTier: .fps240), 8)
        XCTAssertEqual(catalog.minimumDetectableChange(for: .groundContactTime, fpsTier: .fps120), 12)
        XCTAssertNil(catalog.minimumDetectableChange(for: .groundContactTime, fpsTier: .fps60), "no prior where the value is only an estimate")
        XCTAssertNil(catalog.minimumDetectableChange(for: .groundContactTime, fpsTier: .below60))
        // The spec gives no MDC for these; nothing is invented.
        for metric in [MetricID.verticalRatio, .dutyFactor, .speed, .neckFlexion, .elbowRange, .armCrossover, .watchCadence] {
            XCTAssertNil(catalog.minimumDetectableChange(for: metric, fpsTier: .fps240), metric.rawValue)
        }
        XCTAssertEqual(catalog.estimatePlusMinus(for: .groundContactTime, fpsTier: .fps60), 17)
        XCTAssertNil(catalog.estimatePlusMinus(for: .groundContactTime, fpsTier: .fps120))
    }

    /// Required steps: "S1: 6; angle metrics: 4".
    func testRequiredSteps() throws {
        let catalog = try Fixtures.catalog()
        XCTAssertEqual(catalog.requiredSteps(for: .cadence), 6)
        for metric in [MetricID.shankAngleAtIC, .kneeFlexionAtIC, .peakStanceKneeFlexion, .trunkLean, .footStrikeAngle, .hipExtensionAtTO,
                       .footLandingDistance] {
            XCTAssertEqual(catalog.requiredSteps(for: metric), 4, metric.rawValue)
        }
        for metric in [MetricID.verticalOscillation, .verticalRatio, .groundContactTime, .dutyFactor, .stepLength] {
            XCTAssertEqual(catalog.requiredSteps(for: metric), 6, metric.rawValue)
        }
        XCTAssertEqual(catalog.requiredSteps(for: .watchPower), 1, "metrics without a row never divide by zero")
    }

    /// The confidence columns of the spec tables, as data.
    func testConfidenceRulesMatchTheSpecTables() throws {
        let catalog = try Fixtures.catalog()
        func best(_ metric: MetricID) -> ConfidenceTier { catalog.confidenceRules(for: metric).bestAchievableTier }
        XCTAssertEqual(best(.cadence), .high)
        XCTAssertEqual(best(.footLandingDistance), .medium)
        XCTAssertEqual(best(.shankAngleAtIC), .high)
        XCTAssertEqual(best(.kneeFlexionAtIC), .high)
        XCTAssertEqual(best(.peakStanceKneeFlexion), .medium)
        XCTAssertEqual(best(.trunkLean), .medium)
        XCTAssertEqual(best(.verticalOscillation), .medium)
        XCTAssertEqual(best(.groundContactTime), .high)
        XCTAssertEqual(best(.footStrikeAngle), .medium)
        XCTAssertEqual(best(.speed), .high)
        XCTAssertEqual(best(.hipExtensionAtTO), .medium)
        XCTAssertEqual(best(.pelvicDropLeft), .medium)
        let contact = catalog.confidenceRules(for: .groundContactTime)
        XCTAssertEqual(contact.ceiling(for: .fps240), .high)
        XCTAssertEqual(contact.ceiling(for: .fps120), .medium)
        XCTAssertEqual(contact.ceiling(for: .fps60), .low)
        XCTAssertEqual(contact.ceiling(for: .below60), .notReported)
        XCTAssertEqual(contact.withoutFootModel, .low)
        XCTAssertEqual(catalog.confidenceRules(for: .footLandingDistance).withoutFootModel, .low)
        XCTAssertEqual(catalog.confidenceRules(for: .footStrikeAngle).withoutFootModel, .notReported)
        XCTAssertEqual(catalog.confidenceRules(for: .footStrikeAngle).ceiling(for: .fps60), .notReported)
        XCTAssertEqual(catalog.confidenceRules(for: .speed).ceiling(for: .treadmill), .high)
        XCTAssertEqual(catalog.confidenceRules(for: .speed).ceiling(for: .outdoor), .medium)
        XCTAssertEqual(catalog.confidenceRules(for: .trunkLean).shoulderConfidenceBelow, 0.5)
        XCTAssertEqual(catalog.confidenceRules(for: .pelvicDropLeft).requiredHipConfidence, 0.6)
        XCTAssertEqual(catalog.confidenceRules(for: .symmetryFootLanding).requiresBothDirections, true)
        XCTAssertEqual(catalog.confidenceRules(for: .cadence).ceiling(for: .below60), .medium, "S1: high at ≥ 60 fps")
    }

    // MARK: - Typed errors

    /// The real file as a mutable JSON tree.
    private func tree() throws -> [String: Any] {
        let object = try JSONSerialization.jsonObject(with: FormlineResources.data(for: .bands))
        return try XCTUnwrap(object as? [String: Any])
    }

    private func decodeError(_ tree: [String: Any], file: StaticString = #filePath, line: UInt = #line) throws -> BandsCatalogError? {
        let data = try JSONSerialization.data(withJSONObject: tree)
        do {
            _ = try BandsCatalog.decode(data)
            XCTFail("expected the catalog to be rejected", file: file, line: line)
            return nil
        } catch let error as BandsCatalogError {
            return error
        }
    }

    private func mutatingMetric(_ key: String, _ change: (inout [String: Any]) -> Void) throws -> [String: Any] {
        var root = try tree()
        var metrics = try XCTUnwrap(root["metrics"] as? [String: Any])
        var row = try XCTUnwrap(metrics[key] as? [String: Any])
        change(&row)
        metrics[key] = row
        root["metrics"] = metrics
        return root
    }

    private func mutatingSpeedRows(_ change: (inout [[String: Any]]) -> Void) throws -> [String: Any] {
        var root = try tree()
        var table = try XCTUnwrap(root["speedTable"] as? [String: Any])
        var rows = try XCTUnwrap(table["rows"] as? [[String: Any]])
        change(&rows)
        table["rows"] = rows
        root["speedTable"] = table
        return root
    }

    func testUnknownMetricKeyIsATypedError() throws {
        var root = try tree()
        var metrics = try XCTUnwrap(root["metrics"] as? [String: Any])
        metrics["S99"] = metrics["S5"]
        root["metrics"] = metrics
        XCTAssertEqual(try decodeError(root), .unknownMetricKey("S99"))
    }

    func testInvertedBandsAreTypedErrors() throws {
        let fixed = try mutatingMetric("S2") { $0["band"] = ["lower": 25, "upper": 10] }
        XCTAssertEqual(try decodeError(fixed), .invertedBand("S2"))
        let empty = try mutatingMetric("S6") { $0["band"] = ["lower": 5, "upper": 5] }
        XCTAssertEqual(try decodeError(empty), .invertedBand("S6"))
        let speedRow = try mutatingSpeedRows { $0[2]["cadence"] = ["lower": 188, "upper": 170] }
        XCTAssertEqual(try decodeError(speedRow), .invertedBand("speed 4.0 cadence"))
    }

    func testMissingRowsAreTypedErrors() throws {
        var root = try tree()
        var metrics = try XCTUnwrap(root["metrics"] as? [String: Any])
        metrics["S7"] = nil
        root["metrics"] = metrics
        XCTAssertEqual(try decodeError(root), .missingMetric(.verticalOscillation))

        let noRows = try mutatingSpeedRows { $0.removeAll() }
        XCTAssertEqual(try decodeError(noRows), .emptySpeedTable)
        // The row used for an unknown speed must exist.
        let noDefault = try mutatingSpeedRows { $0.remove(at: 1) }
        XCTAssertEqual(try decodeError(noDefault), .missingSpeedRow(3.3))
        let unsorted = try mutatingSpeedRows { $0.swapAt(0, 3) }
        XCTAssertEqual(try decodeError(unsorted), .unsortedSpeedTable)
        // A banded status policy without a band.
        let noBand = try mutatingMetric("S5") { $0["band"] = NSNull() }
        XCTAssertEqual(try decodeError(noBand), .missingBand(.peakStanceKneeFlexion))
    }

    func testOtherDefectsAreTypedErrors() throws {
        XCTAssertEqual(try decodeError(try mutatingMetric("S3") { $0["grades"] = [] as [String] }), .invalidGrades(.shankAngleAtIC))
        XCTAssertEqual(try decodeError(try mutatingMetric("S3") { $0["grades"] = ["A", "B", "C"] }), .invalidGrades(.shankAngleAtIC))
        XCTAssertEqual(try decodeError(try mutatingMetric("S1") { $0["requiredSteps"] = 0 }), .invalidRequiredSteps(.cadence))
        XCTAssertEqual(try decodeError(try mutatingMetric("S1") { $0["minimumDetectableChange"] = ["allFrameRates": -3] }),
                       .invalidMinimumDetectableChange(.cadence))
        XCTAssertEqual(try decodeError(try mutatingMetric("S8") { $0["minimumDetectableChange"] = ["byFrameRate": ["fps480": 4]] }),
                       .unknownFrameRateTier(.groundContactTime, "fps480"))
        XCTAssertEqual(try decodeError(try mutatingMetric("S11") { $0["confidence"] = ["ceilingByEnvironment": ["track": "high"]] }),
                       .unknownEnvironment(.speed, "track"))
        XCTAssertEqual(try decodeError(try mutatingMetric("S6") { $0["confidence"] = ["shoulderConfidenceBelow": 1.5] }), .invalidThreshold(.trunkLean))
        XCTAssertEqual(try decodeError(try mutatingMetric("S9") { $0["footStrike"] = ["rearfootAbove": -2, "forefootBelow": 8] }),
                       .invalidThreshold(.footStrikeAngle))
        var versionZero = try tree()
        versionZero["version"] = 0
        XCTAssertEqual(try decodeError(versionZero), .invalidVersion(0))
    }

    func testMalformedInputIsATypedError() {
        for text in ["", "not json", "[]", #"{ "version": 0, "placeholder": true }"#, #"{ "version": 1 }"#] {
            XCTAssertThrowsError(try BandsCatalog.decode(Data(text.utf8)), text) { error in
                guard case BandsCatalogError.malformed = error else {
                    XCTFail("expected .malformed for \(text), got \(error)")
                    return
                }
            }
        }
    }

    func testEveryErrorHasADescription() {
        let errors: [BandsCatalogError] = [
            .malformed("x"), .invalidVersion(0), .unknownMetricKey("S99"), .missingMetric(.cadence), .emptySpeedTable, .unsortedSpeedTable,
            .missingSpeedRow(3.3), .invertedBand("S2"), .nonFiniteNumber("S2"), .missingBand(.cadence), .invalidGrades(.cadence),
            .invalidRequiredSteps(.cadence), .invalidMinimumDetectableChange(.cadence), .unknownFrameRateTier(.cadence, "x"),
            .unknownEnvironment(.cadence, "x"), .invalidThreshold(.cadence),
        ]
        XCTAssertEqual(Set(errors.map(\.description)).count, errors.count)
    }
}
