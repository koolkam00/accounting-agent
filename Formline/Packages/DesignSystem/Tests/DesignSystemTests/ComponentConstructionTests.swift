#if canImport(SwiftUI)
import Core
import SwiftUI
import XCTest
@testable import DesignSystem

/// Construction only: every component can be built for every case of the status types it shows.
/// (No snapshot or rendering infrastructure; layout is reviewed in the `#Preview`s.)
@MainActor
final class ComponentConstructionTests: XCTestCase {
    private let spm = UnitText(metric: .cadence)

    func testStatusComponentsConstructForEveryCase() {
        for status in BandStatus.allCases {
            for source in BandSource.allCases {
                _ = StatusChip(status, source: source)
                _ = StatusChip(status, source: source, isCompact: true)
            }
        }
        for tier in ConfidenceTier.allCases {
            _ = ConfidenceBadge(tier)
            _ = ConfidenceBadge(tier, isCompact: true)
        }
        for verdict in ComparisonVerdict.allCases {
            _ = VerdictPill(verdict)
        }
        for grade in EvidenceGrade.allCases {
            _ = EvidenceGradeBadge(grade)
            _ = EvidenceGradeBadge(grade, isCompact: true)
        }
    }

    func testMetricRowAndIntervalTextConstruct() {
        let interval = IntervalTextModel.plusMinus(3, unit: spm)
        _ = IntervalText(interval)
        _ = IntervalText(interval95: ValueInterval(lower: 169, upper: 175), unit: spm)
        for tier in ConfidenceTier.allCases {
            _ = MetricRow(name: "Cadence", value: 172, unit: spm, confidence: tier, status: .typical, interval: interval)
        }
        _ = MetricRow(MetricRowModel(name: "Foot strike", valueText: "Midfoot", unitText: "", confidence: .medium))
        _ = MetricRow(name: "Cadence", value: nil, unit: spm, confidence: .notReported)
    }

    func testBandGaugeConstructs() {
        let band = ValueInterval(lower: 162, upper: 180)
        _ = BandGauge(BandGaugeModel(value: 172, primaryBand: band, unit: spm), label: "Cadence")
        _ = BandGauge(BandGaugeModel(value: nil, primaryBand: band, unit: spm), label: "Cadence")
        _ = BandGauge(BandGaugeModel(value: 190, primaryBand: ValueInterval(lower: 166, upper: 176), primarySource: .personal,
                                     secondaryBand: band, unit: spm),
                      label: "Cadence")
    }

    func testContainersAndNoticesConstruct() {
        _ = Card { Text(verbatim: "Content") }
        _ = Card(padding: Spacing.sm, accessibilityLabel: "Summary") { EmptyView() }
        _ = SectionHeader("Your form")
        _ = SectionHeader("History", subtitle: "Side view", actionTitle: "See all") {}
        _ = EmptyStateView(title: "No runs filmed yet", message: "Film a run to get started.")
        _ = EmptyStateView(symbol: IconName.watch, title: "No Watch runs yet", message: "Runs appear here.", actionTitle: "Retry") {}
        _ = InfoBanner.pain
        for kind in BannerKind.allCases {
            _ = InfoBanner(kind: kind, title: "Title", message: "Message")
            _ = InfoBanner(kind: kind, message: "Message")
        }
        _ = AdaptiveStack { Text(verbatim: "a"); Text(verbatim: "b") }
        _ = FittingStack { Text(verbatim: "a"); Text(verbatim: "b") }
    }

    func testFocusCardConstructs() {
        let model = FocusCardModel(title: "Foot landing distance", message: "Lands ahead of the hips.", status: .outside, confidence: .medium)
        _ = FocusCard(model)
        _ = FocusCard(model, actionTitle: "See drills") {}
    }

    func testStageProgressViewConstructsForEveryStage() {
        for stage in AnalysisStage.allCases {
            _ = StageProgressView(AnalysisProgress(stage: stage, fraction: 0.5))
            _ = StageProgressView(model: StageProgressModel(stage: stage, fraction: 1))
        }
    }

    func testButtonStylesConstruct() {
        _ = PrimaryButtonStyle()
        _ = PrimaryButtonStyle(fillsWidth: false)
        _ = SecondaryButtonStyle()
        _ = Button("Film a run") {}.buttonStyle(.formlinePrimary)
        _ = Button("Import a clip") {}.buttonStyle(.formlineSecondary)
    }

    func testTokenBridgesConstructForEveryToken() {
        for token in ColorToken.allCases {
            _ = Color(token: token)
            _ = Text(verbatim: "x").foregroundStyle(token)
            _ = Text(verbatim: "x").foregroundStyle(.token(token))
            _ = token.light.resolvedColor
        }
        for role in TextRole.allCases {
            _ = Font.formline(role)
            _ = Text(verbatim: "x").textRole(role)
            _ = Text(verbatim: "x").textRole(role, color: .textPrimary)
        }
        XCTAssertEqual(PaletteVariant(ColorScheme.dark), .dark)
        XCTAssertEqual(PaletteVariant(ColorScheme.light), .light)
    }
}
#endif
