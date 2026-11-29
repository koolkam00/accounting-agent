import Core
import XCTest
@testable import Coaching

final class ShareCardTests: XCTestCase {
    private let composer = SummaryComposer(flags: Fixture.allFlagsOn)
    private let overstride = FocusTarget(metric: .footLandingDistance, direction: .aboveBand)
    private let bounce = FocusTarget(metric: .verticalOscillation, direction: .aboveBand)

    func testCardHasTitleDateFocusLineAndFooter() {
        let card = composer.shareCard(for: Fixture.analysis(focusedOn: [overstride], tier: .medium))
        XCTAssertEqual(card.title, "My running form")
        XCTAssertEqual(card.date, Fixture.date)
        XCTAssertEqual(card.focusLine, "Focus: Land closer to under your hips")
        XCTAssertEqual(card.footer, "Analysed on device with Formline")
        XCTAssertEqual(ShareCardContent.footerText, "Analysed on device with Formline")
    }

    /// "Up to four metric lines each with its confidence label": the Focus first, then the headline values.
    func testUpToFourMetricLinesEachWithItsConfidenceLabel() {
        let card = composer.shareCard(for: Fixture.analysis(focusedOn: [overstride], tier: .medium))
        XCTAssertEqual(card.metricLines.map(\.metric), [.footLandingDistance, .cadence, .groundContactTime, .verticalOscillation])
        XCTAssertEqual(card.metricLines[0].name, "Foot landing distance")
        XCTAssertEqual(card.metricLines[0].valueText, "31 % leg length")
        XCTAssertEqual(card.metricLines[0].confidence, .medium)
        XCTAssertEqual(card.metricLines[0].confidenceLabel, "Medium confidence")
        XCTAssertEqual(card.metricLines[1].confidenceLabel, "High confidence")
        XCTAssertEqual(card.metricLines[1].accessibilityLabel, "Cadence, 172 spm, High confidence")
        for analysis in SummaryComposerTests.sweep() {
            let lines = composer.shareCard(for: analysis).metricLines
            XCTAssertLessThanOrEqual(lines.count, 4)
            XCTAssertEqual(Set(lines.map(\.metric)).count, lines.count)
            for line in lines {
                XCTAssertFalse(line.confidenceLabel.isEmpty, "every line states its confidence in words")
                XCTAssertFalse(line.valueText.isEmpty)
                XCTAssertGreaterThanOrEqual(line.confidence, .medium)
            }
        }
    }

    func testTwoFocusItemsBothAppear() {
        let card = composer.shareCard(for: Fixture.analysis(focusedOn: [overstride, bounce]))
        XCTAssertEqual(card.focusLine, "Focus: Land closer to under your hips · Also: Send your effort forward, not up")
        XCTAssertEqual(Array(card.metricLines.map(\.metric).prefix(2)), [.footLandingDistance, .verticalOscillation])
    }

    /// A card travels without its context, so values the app is unsure of stay off it.
    func testLowConfidenceAndUnreportedValuesStayOffTheCard() {
        var metrics = Fixture.typicalSideMetrics()
        metrics[0] = Fixture.metric(.cadence, 172, tier: .low)
        metrics[8] = MetricValue.notReported(.groundContactTime, reasons: [.lowFps])
        let card = composer.shareCard(for: Fixture.analysis(metrics: metrics, focus: FocusSelection(state: .nothingStandsOut)))
        XCTAssertFalse(card.metricLines.contains { $0.metric == .cadence || $0.metric == .groundContactTime })
        XCTAssertEqual(card.metricLines.count, 4)
        XCTAssertEqual(card.focusLine, "Focus: nothing stands out")

        let unsure = composer.shareCard(for: Fixture.notEnoughConfidence())
        XCTAssertEqual(unsure.metricLines, [])
        XCTAssertEqual(unsure.focusLine, "Focus: not enough to go on from this clip")
    }

    /// Foot strike is descriptive only and never goes on the card; nor does any metric whose flag is off.
    func testFootStrikeAndGatedMetricsNeverAppear() {
        let metrics = Fixture.typicalSideMetrics() + [Fixture.metric(.footStrikeAngle, 12), Fixture.metric(.hipExtensionAtTO, 15)]
        let card = SummaryComposer(flags: .defaults).shareCard(for: Fixture.analysis(metrics: metrics, focus: FocusSelection(state: .nothingStandsOut)))
        XCTAssertFalse(card.metricLines.contains { $0.metric == .footStrikeAngle || $0.metric == .hipExtensionAtTO })
    }

    func testRearViewCardShowsRearMetrics() {
        let hipDrop = FocusTarget(metric: .pelvicDropLeft, direction: .aboveBand)
        var analysis = Fixture.analysis(focusedOn: [hipDrop])
        analysis.metrics.append(Fixture.metric(.stepWidth, 8))
        let card = composer.shareCard(for: analysis)
        XCTAssertEqual(card.metricLines.map(\.metric), [.pelvicDropLeft, .stepWidth])
        XCTAssertTrue(card.focusLine.contains("left leg"))
    }

    func testCustomTitleAndCap() {
        let card = composer.shareCard(for: Fixture.nothingStandsOut(), title: "Tuesday treadmill")
        XCTAssertEqual(card.title, "Tuesday treadmill")
        let line = ShareCardMetricLine(metric: .cadence, name: "Cadence", valueText: "172 spm", confidence: .high, confidenceLabel: "High confidence")
        let crowded = ShareCardContent(title: "t", date: Fixture.date, metricLines: Array(repeating: line, count: 9), focusLine: "f")
        XCTAssertEqual(crowded.metricLines.count, ShareCardContent.maximumMetricLines)
    }

    func testCardIsDeterministicAndCodable() throws {
        let analysis = Fixture.analysis(focusedOn: [overstride, bounce])
        let card = composer.shareCard(for: analysis)
        XCTAssertEqual(card, composer.shareCard(for: analysis))
        XCTAssertEqual(try JSONDecoder().decode(ShareCardContent.self, from: JSONEncoder().encode(card)), card)
    }
}
