import Core
import Foundation
import XCTest
@testable import MetricsKit

/// Spec §4.1: typical = inside the band; watch = outside by ≤ 25 % of the band width; outside = beyond that;
/// distanceOutside = max(0, |value − nearest edge|) / bandWidth (0 when inside).
final class BandClassifierTests: XCTestCase {
    private let classifier = BandClassifier()

    func testInsideTheBandIsTypicalIncludingBothEdges() {
        let band = ValueInterval(lower: 10, upper: 25)
        for value in [10, 10.0001, 17.5, 24.9999, 25] {
            let judgement = classifier.classify(value: value, band: band)
            XCTAssertEqual(judgement.status, .typical, "\(value)")
            XCTAssertEqual(judgement.distanceOutside, 0)
        }
    }

    /// "watch = outside by ≤ 25 % of the band width": exactly a quarter width outside is still watch.
    func testWatchUpToExactlyAQuarterOfTheBandWidth() {
        // Width 15 → a quarter is 3.75.
        let band = ValueInterval(lower: 10, upper: 25)
        XCTAssertEqual(classifier.classify(value: 25.0001, band: band).status, .watch)
        XCTAssertEqual(classifier.classify(value: 28.75, band: band).status, .watch, "exactly 25 % above")
        XCTAssertEqual(classifier.classify(value: 28.7501, band: band).status, .outside)
        XCTAssertEqual(classifier.classify(value: 9.9999, band: band).status, .watch)
        XCTAssertEqual(classifier.classify(value: 6.25, band: band).status, .watch, "exactly 25 % below")
        XCTAssertEqual(classifier.classify(value: 6.2499, band: band).status, .outside)
        XCTAssertEqual(classifier.classify(value: -40, band: band).status, .outside)
    }

    func testExactBoundariesOfEverySpecBand() throws {
        let catalog = try Fixtures.catalog()
        let metrics: [MetricID] = [.cadence, .footLandingDistance, .shankAngleAtIC, .kneeFlexionAtIC, .peakStanceKneeFlexion,
                                   .trunkLean, .verticalOscillation, .verticalRatio, .groundContactTime]
        for metric in metrics {
            for speed in [2.5, 3.3, 3.65, 4.0, 5.0] {
                let band = try XCTUnwrap(catalog.populationBand(for: metric, speed: speed)).primary
                let quarter = 0.25 * band.width
                XCTAssertEqual(classifier.classify(value: band.lower, band: band).status, .typical, metric.rawValue)
                XCTAssertEqual(classifier.classify(value: band.upper, band: band).status, .typical, metric.rawValue)
                XCTAssertEqual(classifier.classify(value: band.upper + quarter, band: band).status, .watch, "\(metric.rawValue) @\(speed)")
                XCTAssertEqual(classifier.classify(value: band.lower - quarter, band: band).status, .watch, "\(metric.rawValue) @\(speed)")
                XCTAssertEqual(classifier.classify(value: band.upper + quarter * 1.001, band: band).status, .outside, metric.rawValue)
                XCTAssertEqual(classifier.classify(value: band.lower - quarter * 1.001, band: band).status, .outside, metric.rawValue)
                XCTAssertEqual(classifier.classify(value: band.upper + quarter, band: band).distanceOutside, 0.25, accuracy: 1e-9)
            }
        }
    }

    /// "distanceOutside = max(0, |value − nearest edge|) / bandWidth (0 when inside)".
    func testDistanceOutside() {
        let band = ValueInterval(lower: 3, upper: 12)     // width 9
        XCTAssertEqual(classifier.distanceOutside(value: 7, band: band), 0)
        XCTAssertEqual(classifier.distanceOutside(value: 3, band: band), 0)
        XCTAssertEqual(classifier.distanceOutside(value: 12, band: band), 0)
        XCTAssertEqual(classifier.distanceOutside(value: 16.5, band: band), 0.5, accuracy: 1e-12)
        XCTAssertEqual(classifier.distanceOutside(value: -6, band: band), 1, accuracy: 1e-12)
        XCTAssertEqual(classifier.distanceOutside(value: .nan, band: band), 0)
        XCTAssertEqual(classifier.classify(value: 16.5, band: band).distanceOutside, 0.5, accuracy: 1e-12)
    }

    func testBandWithoutWidth() {
        let band = ValueInterval(lower: 5, upper: 5)
        XCTAssertEqual(classifier.classify(value: 5, band: band), BandJudgement(status: .typical, distanceOutside: 0))
        XCTAssertEqual(classifier.classify(value: 5.1, band: band), BandJudgement(status: .outside, distanceOutside: 0))
        XCTAssertEqual(classifier.classify(value: .infinity, band: band), .notMeasured)
    }

    /// "Low-confidence values never get a status chip and are never used for the Focus."
    func testLowConfidenceAndMissingValuesAreNotMeasured() {
        let band = ValueInterval(lower: 10, upper: 25)
        for tier in [ConfidenceTier.low, .notReported] {
            for value in [17.0, 40, -5] {
                XCTAssertEqual(classifier.judge(value: value, band: band, confidence: tier, policy: .band), .notMeasured)
                XCTAssertEqual(classifier.judge(value: value, band: band, confidence: tier, policy: .alwaysTypical), .notMeasured)
            }
        }
        XCTAssertEqual(classifier.judge(value: nil, band: band, confidence: .high, policy: .band), .notMeasured)
        XCTAssertEqual(classifier.judge(value: 40, band: band, confidence: .medium, policy: .band).status, .outside)
        XCTAssertEqual(classifier.judge(value: 40, band: band, confidence: .high, policy: .band).distanceOutside, 1, accuracy: 1e-12)
    }

    func testStatusPolicies() {
        let band = ValueInterval(lower: -10, upper: 10)
        // S9: "Status always typical."
        XCTAssertEqual(classifier.judge(value: 30, band: nil, confidence: .medium, policy: .alwaysTypical), BandJudgement(status: .typical, distanceOutside: 0))
        // Descriptive → not measured, with or without a band.
        XCTAssertEqual(classifier.judge(value: 3.3, band: nil, confidence: .high, policy: .descriptive), .notMeasured)
        XCTAssertEqual(classifier.judge(value: 30, band: band, confidence: .high, policy: .descriptive), .notMeasured)
        // S13: "> 10 % watch" — never outside.
        XCTAssertEqual(classifier.judge(value: 9, band: band, confidence: .high, policy: .watchOnly).status, .typical)
        XCTAssertEqual(classifier.judge(value: 12, band: band, confidence: .high, policy: .watchOnly).status, .watch)
        XCTAssertEqual(classifier.judge(value: 60, band: band, confidence: .high, policy: .watchOnly).status, .watch)
        XCTAssertEqual(classifier.judge(value: 60, band: band, confidence: .high, policy: .watchOnly).distanceOutside, 2.5, accuracy: 1e-12)
        // A banded policy without a band cannot judge.
        XCTAssertEqual(classifier.judge(value: 9, band: nil, confidence: .high, policy: .band), .notMeasured)
    }

    /// S6: "3–12° (B); backward → watch".
    func testTrunkLeanBackwardIsWatch() throws {
        let catalog = try Fixtures.catalog()
        let band = try XCTUnwrap(catalog.populationBand(for: .trunkLean, speed: nil)).primary
        let overrides = catalog.statusOverrides(for: .trunkLean)
        func judge(_ value: Double) -> BandJudgement {
            classifier.judge(value: value, band: band, confidence: .medium, policy: catalog.statusPolicy(for: .trunkLean), overrides: overrides)
        }
        XCTAssertEqual(judge(7).status, .typical)
        XCTAssertEqual(judge(2).status, .watch)
        XCTAssertEqual(judge(-0.5).status, .watch, "backward lean is watch, although it is more than a quarter width below the band")
        XCTAssertEqual(judge(-8).status, .watch)
        XCTAssertEqual(judge(-3).distanceOutside, 6.0 / 9.0, accuracy: 1e-12, "the distance still says how far outside")
        XCTAssertEqual(judge(0).status, .outside, "exactly upright is not backward; the band rule applies")
        XCTAssertEqual(judge(20).status, .outside)
    }
}
