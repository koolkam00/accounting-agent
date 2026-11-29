import Core
import Foundation
import TestSupport
import XCTest
@testable import MetricsKit

/// Spec §4.1: "After 3 comparable sessions, a metric's primary band becomes the runner's rolling band (median ±
/// 1.5 × IQR of their last 6 comparable sessions). The population band becomes secondary."
final class PersonalBaselineTests: XCTestCase {
    private var builder: PersonalBaselineBuilder!
    private let current = Samples.captureMetadata(id: Samples.uuid(999), capturedAt: Samples.referenceDate.addingTimeInterval(100 * 86_400))

    override func setUpWithError() throws {
        builder = PersonalBaselineBuilder(bands: try Fixtures.catalog())
    }

    /// A session `day` days after the reference date with the given cadence and knee flexion.
    private func session(day: Int, cadence: Double, knee: Double = 15, kneeTier: ConfidenceTier = .high,
                         environment: CaptureEnvironment = .treadmill, speed: Double? = 3.3, view: CameraView = .side) -> SessionAnalysis {
        let date = Samples.referenceDate.addingTimeInterval(Double(day) * 86_400)
        let capture = Samples.captureMetadata(id: Samples.uuid(300 + day), capturedAt: date, view: view, environment: environment)
        return Samples.sessionAnalysis(id: Samples.uuid(400 + day), createdAt: date, capture: capture,
                                       metrics: [Samples.metricValue(.cadence, value: cadence), Samples.metricValue(.kneeFlexionAtIC, value: knee, tier: kneeTier)],
                                       speedMetersPerSecond: speed)
    }

    func testTwoSessionsKeepThePopulationBand() {
        let baseline = builder.baseline(for: current, speed: 3.3, history: [session(day: 1, cadence: 168), session(day: 2, cadence: 172)])
        XCTAssertEqual(baseline.comparableSessionCount, 2)
        XCTAssertTrue(baseline.isEmpty)
        XCTAssertNil(baseline.band(for: .cadence))
        XCTAssertTrue(builder.baseline(for: current, speed: 3.3, history: []).isEmpty)
    }

    func testThreeSessionsGiveAPersonalBand() throws {
        let history = [session(day: 1, cadence: 160), session(day: 2, cadence: 170), session(day: 3, cadence: 180)]
        let baseline = builder.baseline(for: current, speed: 3.3, history: history)
        XCTAssertEqual(baseline.comparableSessionCount, 3)
        let entry = try XCTUnwrap(baseline.entries[.cadence])
        // median 170, IQR (type 7) = 175 − 165 = 10 → 170 ± 15.
        XCTAssertEqual(entry.median, 170)
        XCTAssertEqual(entry.iqr, 10)
        XCTAssertEqual(entry.sessionCount, 3)
        XCTAssertEqual(entry.band, ValueInterval(lower: 155, upper: 185))
        XCTAssertEqual(baseline.band(for: .cadence), ValueInterval(lower: 155, upper: 185))
    }

    /// "…of their last 6 comparable sessions": older sessions drop out.
    func testOnlyTheLastSixSessionsCount() throws {
        // Eight sessions; the two oldest are wild and must be ignored.
        let cadences: [Double] = [120, 240, 166, 168, 170, 172, 174, 176]
        let history = cadences.enumerated().map { session(day: $0.offset + 1, cadence: $0.element) }
        let baseline = builder.baseline(for: current, speed: 3.3, history: history.shuffled(using: &seeded))
        XCTAssertEqual(baseline.comparableSessionCount, 8)
        let entry = try XCTUnwrap(baseline.entries[.cadence])
        XCTAssertEqual(entry.sessionCount, 6)
        let lastSix: [Double] = [166, 168, 170, 172, 174, 176]
        let median = try XCTUnwrap(Stats.median(lastSix))
        let iqr = try XCTUnwrap(Stats.iqr(lastSix))
        XCTAssertEqual(entry.median, median)
        XCTAssertEqual(entry.band.lower, median - 1.5 * iqr, accuracy: 1e-9)
        XCTAssertEqual(entry.band.upper, median + 1.5 * iqr, accuracy: 1e-9)
    }

    private var seeded = SeededGenerator(seed: 7)

    /// Only comparable sessions count: same view and environment, speed within 10 %.
    func testOnlyComparableSessionsCount() {
        let history = [
            session(day: 1, cadence: 168), session(day: 2, cadence: 170),
            session(day: 3, cadence: 150, environment: .outdoor),       // different environment
            session(day: 4, cadence: 190, speed: 4.5),                  // different pace
            session(day: 5, cadence: 100, view: .rear),                 // different view
        ]
        let baseline = builder.baseline(for: current, speed: 3.3, history: history)
        XCTAssertEqual(baseline.comparableSessionCount, 2)
        XCTAssertTrue(baseline.isEmpty, "two comparable sessions are not enough, however many others exist")
        // The same history is enough for an outdoor clip at 4.5 m/s? No: one session each.
        let fast = builder.baseline(for: current, speed: 4.5, history: history)
        XCTAssertEqual(fast.comparableSessionCount, 1)
    }

    /// "only values at ≥ medium confidence".
    func testOnlyValuesAtMediumConfidenceOrBetterCount() throws {
        let history = [
            session(day: 1, cadence: 168, knee: 14, kneeTier: .low), session(day: 2, cadence: 170, knee: 15, kneeTier: .medium),
            session(day: 3, cadence: 172, knee: 16, kneeTier: .notReported), session(day: 4, cadence: 174, knee: 17, kneeTier: .high),
        ]
        let baseline = builder.baseline(for: current, speed: 3.3, history: history)
        XCTAssertEqual(baseline.comparableSessionCount, 4)
        XCTAssertNotNil(baseline.band(for: .cadence))
        XCTAssertNil(baseline.band(for: .kneeFlexionAtIC), "only two sessions measured the knee well enough")
        // One more good session tips it over.
        let more = builder.baseline(for: current, speed: 3.3, history: history + [session(day: 5, cadence: 170, knee: 16)])
        XCTAssertEqual(try XCTUnwrap(more.entries[.kneeFlexionAtIC]).sessionCount, 3)
    }

    func testTheCurrentClipAndLaterSessionsAreNotHistory() {
        var same = session(day: 3, cadence: 170)
        same.capture.id = current.id
        let later = Samples.referenceDate.addingTimeInterval(200 * 86_400)
        var future = session(day: 4, cadence: 170)
        future.capture.capturedAt = later
        let history = [session(day: 1, cadence: 168), session(day: 2, cadence: 172), same, future]
        XCTAssertEqual(builder.baseline(for: current, speed: 3.3, history: history).comparableSessionCount, 2)
    }

    /// Three near-identical sessions must not produce a band narrower than the measurement can resolve.
    func testBandIsNeverNarrowerThanTheMinimumDetectableChange() throws {
        let history = [session(day: 1, cadence: 170), session(day: 2, cadence: 170), session(day: 3, cadence: 170.2)]
        let entry = try XCTUnwrap(builder.baseline(for: current, speed: 3.3, history: history).entries[.cadence])
        XCTAssertEqual(entry.band, ValueInterval(lower: 167, upper: 173), "median 170 ± MDC 3 spm")
        // Without the catalog there is no floor; a band of zero width is dropped rather than used.
        let identical = [session(day: 1, cadence: 170), session(day: 2, cadence: 170), session(day: 3, cadence: 170)]
        XCTAssertNil(PersonalBaselineBuilder().baseline(for: current, speed: 3.3, history: identical).band(for: .cadence))
        XCTAssertNotNil(PersonalBaselineBuilder().baseline(for: current, speed: 3.3, history: history).band(for: .cadence))
    }

    func testUnknownSpeedIsACautionNotABlocker() {
        let history = [session(day: 1, cadence: 168), session(day: 2, cadence: 170), session(day: 3, cadence: 172)]
        XCTAssertEqual(builder.baseline(for: current, speed: nil, history: history).comparableSessionCount, 3)
    }

    func testBaselineIsCodable() throws {
        let history = [session(day: 1, cadence: 160), session(day: 2, cadence: 170), session(day: 3, cadence: 180)]
        let baseline = builder.baseline(for: current, speed: 3.3, history: history)
        let decoded = try JSONDecoder().decode(PersonalBaseline.self, from: JSONEncoder().encode(baseline))
        XCTAssertEqual(decoded, baseline)
        XCTAssertEqual(PersonalBaselineBuilder.minimumSessions, 3)
        XCTAssertEqual(PersonalBaselineBuilder.windowSize, 6)
        XCTAssertEqual(PersonalBaselineBuilder.iqrMultiplier, 1.5)
    }
}
