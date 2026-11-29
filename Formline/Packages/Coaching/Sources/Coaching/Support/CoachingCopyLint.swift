import Core
import Foundation

/// Copy rules for coaching text, on top of `CopySafety`: no promises about injuries, no score, no recommended
/// foot strike, and nothing about how the foot rolls (the app measures none of that). Tests lint every drill,
/// cue, plan and summary string with this, and generated summaries must pass it before they are shown.
public enum CoachingCopyLint {
    /// Case-insensitive patterns that must never appear in coaching copy.
    public static let coachingPatterns: [(label: String, pattern: String)] = [
        ("injury", #"\binjur"#),
        ("promise", #"\b(guarantee[sd]?|will fix|fixes your|eliminat(e|es|ed|ing))\b"#),
        ("score", #"\b(score[sd]?|scoring|rating|rated)\b|\bout of (100|ten|10)\b|\d\s*/\s*100\b"#),
        ("foot strike advice", #"\b(heel|forefoot|midfoot|rear[\s-]?foot)[\s-]*strik|\b(correct|proper|ideal|perfect|best)\s+(foot\s*strike|landing pattern)"#),
        // Written with optional separators so this file never spells the words it bans.
        ("foot roll", #"\b(over|under)?(pro[-]?nat|supi[-]?nat)|\brear[\s-]?foot"#),
    ]

    /// A cadence of exactly 180 named as a number to hit. Personal ranges are computed, so static copy never needs it.
    public static let fixedCadencePattern = #"\b180\b"#

    /// Labels of every `CopySafety` and coaching rule broken by `text`.
    public static func violations(in text: String) -> [String] {
        CopySafety.violations(in: text) + coachingPatterns.compactMap { matches($0.pattern, in: text) ? $0.label : nil }
    }

    /// True when `text` breaks no `CopySafety` or coaching rule.
    public static func isClean(_ text: String) -> Bool { violations(in: text).isEmpty }

    /// True when static copy names 180 at all. Only meaningful for text without computed numbers.
    public static func mentionsFixedCadence(_ text: String) -> Bool {
        matches(fixedCadencePattern, in: text)
    }

    static func matches(_ pattern: String, in text: String) -> Bool {
        // An unparsable pattern is a programmer error; report it as a violation instead of passing silently.
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return true }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }
}
