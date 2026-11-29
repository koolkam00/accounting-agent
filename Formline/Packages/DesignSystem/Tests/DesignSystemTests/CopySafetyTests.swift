import Core
import XCTest
@testable import DesignSystem

/// Contract A.11 copy rules (`CopySafety`), applied to everything a runner can read or hear.
final class CopySafetyTests: XCTestCase {
    /// Every string the pure layer can produce for the screen or for VoiceOver, including composed ones.
    private func producedCopy() -> [String] {
        var copy: [String] = []
        copy += StatusStyle.all.flatMap { [$0.label, $0.shortLabel, $0.accessibilityLabel] }
        copy += EvidenceGrade.allCases.map(StatusStyle.evidenceDefinition)
        copy += BannerKind.allCases.map(\.spokenPrefix)
        copy += [BannerCopy.pain, FocusCardModel.defaultEyebrow]
        copy += BannerKind.allCases.map { BannerCopy.accessibilityLabel(kind: $0, title: "About pain", message: BannerCopy.pain) }
        copy += AnalysisStage.allCases.map(StageProgressModel.title(for:))
        copy += StageProgressModel.StepState.allCases.map(\.spokenLabel)
        for stage in AnalysisStage.allCases {
            let model = StageProgressModel(stage: stage, fraction: 0.4)
            copy += [model.accessibilityLabel, model.accessibilityValue] + model.steps.map(\.accessibilityLabel)
        }
        for unit in MetricUnit.allCases {
            let names = UnitText.spokenNames(for: unit)
            copy += [names.singular, names.plural]
        }
        for metric in MetricID.allCases {
            let unit = UnitText(metric: metric)
            let band = ValueInterval(lower: 10, upper: 25)
            for source in BandSource.allCases {
                let gauge = BandGaugeModel(value: 18, primaryBand: band, primarySource: source,
                                           secondaryBand: ValueInterval(lower: 8, upper: 28), unit: unit)
                copy += [gauge.primaryCaption, gauge.secondaryCaption ?? "", gauge.accessibilityValue, gauge.valueText ?? ""]
                copy.append(BandGaugeModel(value: nil, primaryBand: band, primarySource: source, unit: unit).accessibilityValue)
                for tier in ConfidenceTier.allCases {
                    for status in BandStatus.allCases {
                        let row = MetricRowModel(name: metric.displayName, value: 18, unit: unit, confidence: tier, status: status,
                                                 bandSource: source, interval: .plusMinus(2, unit: unit, prefix: "Estimate"))
                        copy += [row.accessibilityLabel, row.accessibilityValue, row.displayedValueText, row.displayedUnitText]
                        let focus = FocusCardModel(title: metric.displayName, message: "Typical for runners at your pace.",
                                                   status: status, bandSource: source, confidence: tier)
                        copy += [focus.accessibilityLabel, focus.accessibilityValue]
                    }
                }
            }
            copy += [IntervalTextModel.plusMinus(2, unit: unit).text, IntervalTextModel.plusMinus(2, unit: unit).accessibilityLabel]
            copy.append(IntervalTextModel.range(ValueInterval(lower: 1, upper: 2), unit: unit).accessibilityLabel)
        }
        return copy
    }

    func testEverythingThePureLayerProducesPassesCopySafety() {
        let copy = producedCopy()
        XCTAssertGreaterThan(copy.count, 1_000)
        for text in Set(copy) {
            XCTAssertEqual(CopySafety.violations(in: text), [], "banned wording in: \(text)")
        }
    }

    /// Lints every string literal in the package's sources, which also covers the SwiftUI components and
    /// their previews that Linux cannot compile.
    func testEveryStringLiteralInTheSourcesPassesCopySafety() throws {
        let files = try SourceFiles.all()
        var literalCount = 0
        for file in files {
            for literal in file.stringLiterals {
                literalCount += 1
                XCTAssertEqual(CopySafety.violations(in: literal), [], "\(file.relativePath): \"\(literal)\"")
            }
        }
        XCTAssertGreaterThan(literalCount, 100, "the literal scan found suspiciously little to lint")
    }

    func testTheLiteralScannerFindsLiteralsAndIgnoresComments() {
        let file = SourceFiles.File(relativePath: "x.swift", contents: """
        // "a comment that would not pass the lint"
        let a = "first"; let b = "second \\"quoted\\" text"
            /// "doc comment"
        let c = "Grade \\(grade.rawValue) evidence"
        """)
        XCTAssertEqual(file.stringLiterals, ["first", "second \\\"quoted\\\" text", "Grade \\(grade.rawValue) evidence"])
    }
}
