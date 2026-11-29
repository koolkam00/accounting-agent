import Core
import Foundation

extension StatusStyle {
    /// Style for a band status (§4.1).
    ///
    /// With the default `.population` source the labels are the product phrases. When the runner's own rolling
    /// band is the primary band, pass `.personal`: calling a value "typical for your pace" would then be wrong.
    public static func band(_ status: BandStatus, source: BandSource = .population) -> StatusStyle {
        let personal = source == .personal
        switch status {
        case .typical:
            return StatusStyle(label: personal ? "Typical for you" : "Typical for your pace", shortLabel: "Typical",
                               symbol: IconName.bandTypical, foreground: .bandTypical, background: .bandTypicalBackground)
        case .watch:
            return StatusStyle(label: "Worth watching", shortLabel: "Watch",
                               symbol: IconName.bandWatch, foreground: .bandWatch, background: .bandWatchBackground)
        case .outside:
            return StatusStyle(label: personal ? "Outside your usual range" : "Outside the usual range", shortLabel: "Outside",
                               symbol: IconName.bandOutside, foreground: .bandOutside, background: .bandOutsideBackground)
        case .notMeasured:
            return StatusStyle(label: "Not measured", shortLabel: "Not measured",
                               symbol: IconName.bandNotMeasured, foreground: .bandNotMeasured, background: .bandNotMeasuredBackground)
        }
    }

    /// Style for a confidence tier (§4.7).
    public static func confidence(_ tier: ConfidenceTier) -> StatusStyle {
        switch tier {
        case .high:
            StatusStyle(label: "High confidence", shortLabel: "High",
                        symbol: IconName.confidenceHigh, foreground: .confidenceHigh, background: .confidenceHighBackground)
        case .medium:
            StatusStyle(label: "Medium confidence", shortLabel: "Medium",
                        symbol: IconName.confidenceMedium, foreground: .confidenceMedium, background: .confidenceMediumBackground)
        case .low:
            StatusStyle(label: "Low confidence", shortLabel: "Low",
                        symbol: IconName.confidenceLow, foreground: .confidenceLow, background: .confidenceLowBackground)
        case .notReported:
            StatusStyle(label: "Not reported", shortLabel: "Not reported",
                        symbol: IconName.confidenceNotReported, foreground: .confidenceNotReported,
                        background: .confidenceNotReportedBackground,
                        accessibilityLabel: "Not reported: not enough to go on")
        }
    }

    /// Style for a comparison verdict (§4.7).
    public static func verdict(_ verdict: ComparisonVerdict) -> StatusStyle {
        switch verdict {
        case .realChange:
            StatusStyle(label: "Real change", shortLabel: "Real change",
                        symbol: IconName.verdictRealChange, foreground: .verdictRealChange, background: .verdictRealChangeBackground,
                        accessibilityLabel: "Real change: larger than the smallest real change")
        case .withinNoise:
            StatusStyle(label: "Within noise", shortLabel: "Within noise",
                        symbol: IconName.verdictWithinNoise, foreground: .verdictWithinNoise, background: .verdictWithinNoiseBackground,
                        accessibilityLabel: "Within noise: no larger than the smallest real change")
        case .notComparable:
            StatusStyle(label: "Not comparable", shortLabel: "Not comparable",
                        symbol: IconName.verdictNotComparable, foreground: .verdictNotComparable,
                        background: .verdictNotComparableBackground,
                        accessibilityLabel: "Not comparable: the two sessions differ too much to compare")
        }
    }

    /// Style for an evidence grade (§4.1). The letter is in the label and in the symbol.
    public static func evidence(_ grade: EvidenceGrade) -> StatusStyle {
        let label = "Grade \(grade.rawValue) evidence"
        let spoken = "\(label): \(evidenceDefinition(grade))"
        switch grade {
        case .a:
            return StatusStyle(label: label, shortLabel: "Grade A", symbol: IconName.evidenceA,
                               foreground: .evidenceA, background: .evidenceABackground, accessibilityLabel: spoken)
        case .b:
            return StatusStyle(label: label, shortLabel: "Grade B", symbol: IconName.evidenceB,
                               foreground: .evidenceB, background: .evidenceBBackground, accessibilityLabel: spoken)
        case .c:
            return StatusStyle(label: label, shortLabel: "Grade C", symbol: IconName.evidenceC,
                               foreground: .evidenceC, background: .evidenceCBackground, accessibilityLabel: spoken)
        }
    }

    /// What a grade means, in plain words (§4.1).
    public static func evidenceDefinition(_ grade: EvidenceGrade) -> String {
        switch grade {
        case .a: "consistent across multiple studies"
        case .b: "seen in some studies, with mixed results"
        case .c: "coaching convention or limited evidence"
        }
    }

    /// One style per case of every status family, default wording. Drives the contrast and copy tests.
    public static var allDefault: [StatusStyle] {
        BandStatus.allCases.map { band($0) }
            + ConfidenceTier.allCases.map { confidence($0) }
            + ComparisonVerdict.allCases.map { verdict($0) }
            + EvidenceGrade.allCases.map { evidence($0) }
    }

    /// `allDefault` plus the personal-band wording variants.
    public static var all: [StatusStyle] {
        allDefault + BandStatus.allCases.map { band($0, source: .personal) }
    }
}

extension BandStatus {
    /// Default (population band) style.
    public var style: StatusStyle { .band(self) }
}

extension ConfidenceTier {
    /// Label, symbol and colours for this tier.
    public var style: StatusStyle { .confidence(self) }
}

extension ComparisonVerdict {
    /// Label, symbol and colours for this verdict.
    public var style: StatusStyle { .verdict(self) }
}

extension EvidenceGrade {
    /// Label, symbol and colours for this grade.
    public var style: StatusStyle { .evidence(self) }
}
