import Core
import Foundation
import FormlineResources
import XCTest
@testable import MetricsKit

/// A defective bands.json is refused with a typed error; nothing is repaired silently.
final class BandsCatalogErrorTests: XCTestCase {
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
