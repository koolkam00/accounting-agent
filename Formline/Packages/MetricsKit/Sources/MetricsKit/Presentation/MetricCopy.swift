import Core
import Foundation

/// Every user-facing sentence MetricsKit owns. Plain words, no jargon the runner has not been shown, and none of
/// the words the product may never use (linted against `CopySafety` in the tests).
///
/// Labels for tiers, statuses and verdicts match DesignSystem's `StatusStyle` word for word, so a chip and the
/// sentence next to it never disagree.
public enum MetricCopy {
    // MARK: - Names

    /// Core owns metric names (`MetricID.displayName`); this is the same string.
    public static func title(for metric: MetricID) -> String { metric.displayName }

    // MARK: - Labels

    /// "High confidence", "Medium confidence", "Low confidence", "Not reported".
    public static func label(for tier: ConfidenceTier) -> String {
        switch tier {
        case .high: "High confidence"
        case .medium: "Medium confidence"
        case .low: "Low confidence"
        case .notReported: "Not reported"
        }
    }

    /// What a tier means for the runner, one sentence.
    public static func explanation(for tier: ConfidenceTier) -> String {
        switch tier {
        case .high: "The footage supports this number well."
        case .medium: "A fair measurement. Small differences may not be real."
        case .low: "A rough measurement, shown for interest only. It is not compared with a range and never becomes your Focus."
        case .notReported: "The footage could not support this measurement, so no number is shown."
        }
    }

    /// Status label. With the runner's own band as the primary band, the wording says so.
    public static func label(for status: BandStatus, source: BandSource = .population) -> String {
        let personal = source == .personal
        switch status {
        case .typical: return personal ? "Typical for you" : "Typical for your pace"
        case .watch: return "Worth watching"
        case .outside: return personal ? "Outside your usual range" : "Outside the usual range"
        case .notMeasured: return "Not measured"
        }
    }

    /// One-word status for tight spaces.
    public static func shortLabel(for status: BandStatus) -> String {
        switch status {
        case .typical: "Typical"
        case .watch: "Watch"
        case .outside: "Outside"
        case .notMeasured: "Not measured"
        }
    }

    /// "Real change", "Within noise", "Not comparable".
    public static func label(for verdict: ComparisonVerdict) -> String {
        switch verdict {
        case .realChange: "Real change"
        case .withinNoise: "Within noise"
        case .notComparable: "Not comparable"
        }
    }

    /// The sentence behind a verdict.
    public static func explanation(for verdict: ComparisonVerdict) -> String {
        switch verdict {
        case .realChange: "The change is larger than the smallest real change for this measurement."
        case .withinNoise: "The change is no larger than the smallest real change, so it may only be noise."
        case .notComparable: "The two sessions differ too much to compare."
        }
    }

    /// Shown in place of a verdict when one of the two values is missing or low-confidence.
    public static let noVerdict = "No verdict: this was not measured clearly enough in both sessions."

    /// A description of the landing. Never a judgement: no pattern is correct.
    public static func label(for pattern: FootStrikePattern) -> String {
        switch pattern {
        case .rearfoot: "Heel-first landing"
        case .midfoot: "Flat-foot landing"
        case .forefoot: "Forefoot-first landing"
        }
    }

    /// Heading of the Focus card for each state, including both empty states.
    public static func label(for state: FocusState) -> String {
        switch state {
        case .priorities: "Your Focus"
        case .nothingStandsOut: "Nothing stands out"
        case .notEnoughConfidence: "Not enough to go on"
        }
    }

    /// One sentence under the Focus heading.
    public static func explanation(for state: FocusState) -> String {
        switch state {
        case .priorities: "The one or two things most worth your attention, picked from what we could measure with confidence."
        case .nothingStandsOut: "Everything we could measure with confidence is typical for runners at your pace."
        case .notEnoughConfidence: "Too few measurements were clear enough to pick a priority. Filming again with the live checks usually fixes this."
        }
    }

    /// What an evidence grade means (spec §4.1).
    public static func meaning(of grade: EvidenceGrade) -> String {
        switch grade {
        case .a: "Consistent across multiple studies."
        case .b: "Associations in some studies; mixed or cross-sectional."
        case .c: "Coaching convention or limited evidence."
        }
    }

    /// How to read a joint angle in the chosen convention.
    public static func note(for convention: AngleConvention) -> String {
        switch convention {
        case .flexion: "0° is a straight leg."
        case .included: "180° is a straight leg."
        }
    }

    // MARK: - Fixed lines

    /// S1 evidence line (grade A). There is deliberately no universal cadence target anywhere in the app.
    public static let cadenceEvidence = "+5–10 % at the same speed lowers knee and hip load in lab studies"
    /// S1 caveat shown with the line above.
    public static let cadenceNoUniversalTarget = "There is no single right cadence. Yours is compared with runners at your pace."
    /// S9: descriptive only.
    public static let footStrikeNoCorrectPattern = "No pattern is correct. This describes how you land; it is not something to change."
    /// "smallest real change" is the product's name for the MDC.
    public static let smallestRealChange = "smallest real change"

    /// The row shown where a pronation number would otherwise be expected (contract C2).
    public static let pronationRowTitle = "Why no pronation score?"
    /// Body of that row.
    public static let pronationRowBody = "A phone camera can't measure how your foot rolls reliably enough to put a number on it, and studies don't agree that it should guide shoe choice. We would rather show nothing than guess."

    /// Shown wherever pain data is shown (contract C2).
    public static let painBanner = "Formline describes how you move. It can't tell you why something hurts. If pain is new, sharp, or not settling, see a physiotherapist or doctor."
}
