import Foundation

/// The "no medical claims" hard constraint, as data. Every package lints its user-facing copy against this in tests.
public enum CopySafety {
    /// Case-insensitive patterns that must never appear in user-facing copy.
    public static let bannedPatterns: [(label: String, pattern: String)] = [
        ("diagnose", #"\bdiagnos(e|es|ed|ing|is|tic|tics)\b"#),
        ("treat", #"\btreat(s|ed|ing|ment|ments)?\b"#),
        ("prevent injury", #"\bprevent(s|ed|ing)?\s+(an\s+|any\s+|running\s+)?injur(y|ies)\b"#),
        ("injury prevention", #"\binjury[\s-]+prevention\b"#),
        ("injury risk", #"\binjury[\s-]+risk\b"#),
        ("causes", #"\bcaus(e|es|ed|ing)\b"#),
        ("lab-quality", #"\blab(oratory)?[\s-]+(quality|grade)\b"#),
        ("medical", #"\bmedical(ly)?\b"#),
        ("healthy/unhealthy", #"\b(un)?health(y|ier|iest)\b"#),
        ("cure", #"\bcur(e|es|ed|ing)\b"#),
    ]

    /// Labels of every banned pattern found in `text`.
    public static func violations(in text: String) -> [String] {
        bannedPatterns.compactMap { entry in
            guard let regex = try? NSRegularExpression(pattern: entry.pattern, options: [.caseInsensitive]) else { return entry.label }
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            return regex.firstMatch(in: text, options: [], range: range) == nil ? nil : entry.label
        }
    }

    public static func isClean(_ text: String) -> Bool { violations(in: text).isEmpty }
}
