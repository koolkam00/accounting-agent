import Core
import XCTest
@testable import DesignSystem

/// Spec §1: "status never conveyed by colour alone". Every status has a text label and an SF Symbol.
final class StatusStyleTests: XCTestCase {
    func testBandStatusLabelsAreTheProductPhrases() {
        XCTAssertEqual(StatusStyle.band(.typical).label, "Typical for your pace")
        XCTAssertEqual(StatusStyle.band(.watch).label, "Worth watching")
        XCTAssertEqual(StatusStyle.band(.outside).label, "Outside the usual range")
        XCTAssertEqual(StatusStyle.band(.notMeasured).label, "Not measured")
    }

    func testConfidenceLabelsAreTheProductPhrases() {
        XCTAssertEqual(StatusStyle.confidence(.high).label, "High confidence")
        XCTAssertEqual(StatusStyle.confidence(.medium).label, "Medium confidence")
        XCTAssertEqual(StatusStyle.confidence(.low).label, "Low confidence")
        XCTAssertEqual(StatusStyle.confidence(.notReported).label, "Not reported")
    }

    func testVerdictLabelsAreTheProductPhrases() {
        XCTAssertEqual(StatusStyle.verdict(.realChange).label, "Real change")
        XCTAssertEqual(StatusStyle.verdict(.withinNoise).label, "Within noise")
        XCTAssertEqual(StatusStyle.verdict(.notComparable).label, "Not comparable")
    }

    func testEvidenceLabelsCarryTheGradeLetter() {
        for grade in EvidenceGrade.allCases {
            let style = StatusStyle.evidence(grade)
            XCTAssertEqual(style.label, "Grade \(grade.rawValue) evidence")
            XCTAssertTrue(style.symbol.hasPrefix(grade.rawValue.lowercased() + "."), "the symbol shows the letter too")
            XCTAssertTrue(style.accessibilityLabel.contains(StatusStyle.evidenceDefinition(grade)))
        }
    }

    func testEveryCaseHasANonEmptyLabelSymbolAndSpokenLabel() {
        XCTAssertEqual(StatusStyle.allDefault.count,
                       BandStatus.allCases.count + ConfidenceTier.allCases.count
                           + ComparisonVerdict.allCases.count + EvidenceGrade.allCases.count)
        for style in StatusStyle.all {
            XCTAssertFalse(style.label.trimmingCharacters(in: .whitespaces).isEmpty)
            XCTAssertFalse(style.shortLabel.trimmingCharacters(in: .whitespaces).isEmpty)
            XCTAssertFalse(style.symbol.isEmpty)
            XCTAssertFalse(style.accessibilityLabel.isEmpty)
            XCTAssertTrue(IconName.all.contains(style.symbol), "\(style.symbol) is not an IconName constant")
        }
    }

    func testLabelsAreDistinctAcrossAllStatuses() {
        let labels = StatusStyle.allDefault.map(\.label)
        XCTAssertEqual(Set(labels).count, labels.count, "duplicate label in \(labels)")
        let spoken = StatusStyle.allDefault.map(\.accessibilityLabel)
        XCTAssertEqual(Set(spoken).count, spoken.count, "duplicate spoken label in \(spoken)")
    }

    /// Within one family the symbol alone, and the short label alone, must tell the cases apart.
    func testSymbolsAndShortLabelsAreDistinctWithinEachFamily() {
        let families: [[StatusStyle]] = [
            BandStatus.allCases.map { StatusStyle.band($0) },
            BandStatus.allCases.map { StatusStyle.band($0, source: .personal) },
            ConfidenceTier.allCases.map { StatusStyle.confidence($0) },
            ComparisonVerdict.allCases.map { StatusStyle.verdict($0) },
            EvidenceGrade.allCases.map { StatusStyle.evidence($0) },
        ]
        for family in families {
            XCTAssertEqual(Set(family.map(\.symbol)).count, family.count)
            XCTAssertEqual(Set(family.map(\.shortLabel)).count, family.count)
            XCTAssertEqual(Set(family.map(\.label)).count, family.count)
            XCTAssertEqual(Set(family.map(\.foreground)).count, family.count)
        }
    }

    func testEachStyleUsesItsOwnForegroundAndBackgroundPair() {
        for style in StatusStyle.all {
            XCTAssertEqual(style.background.rawValue, style.foreground.rawValue + "Background")
        }
    }

    func testPersonalBandWordingNeverClaimsPace() {
        XCTAssertEqual(StatusStyle.band(.typical, source: .personal).label, "Typical for you")
        XCTAssertEqual(StatusStyle.band(.outside, source: .personal).label, "Outside your usual range")
        for status in BandStatus.allCases {
            let personal = StatusStyle.band(status, source: .personal)
            let population = StatusStyle.band(status)
            XCTAssertFalse(personal.label.lowercased().contains("pace"))
            XCTAssertEqual(personal.symbol, population.symbol)
            XCTAssertEqual(personal.foreground, population.foreground)
        }
    }

    func testCoreTypeShortcutsMatchTheFactories() {
        XCTAssertEqual(BandStatus.watch.style, .band(.watch))
        XCTAssertEqual(ConfidenceTier.low.style, .confidence(.low))
        XCTAssertEqual(ComparisonVerdict.withinNoise.style, .verdict(.withinNoise))
        XCTAssertEqual(EvidenceGrade.b.style, .evidence(.b))
    }

    /// Contract A.11 copy rules.
    func testAllStatusCopyPassesCopySafety() {
        for style in StatusStyle.all {
            for text in [style.label, style.shortLabel, style.accessibilityLabel] {
                XCTAssertEqual(CopySafety.violations(in: text), [], text)
            }
        }
        for grade in EvidenceGrade.allCases {
            XCTAssertEqual(CopySafety.violations(in: StatusStyle.evidenceDefinition(grade)), [])
        }
    }
}
