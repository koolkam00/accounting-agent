import Foundation

/// Pressure tactics the paywall may never use (spec §1: "No countdown timers, fake discounts, or weekly plans";
/// contract C7: no discounts presented as time-limited). Every string the paywall can show is checked against
/// these in tests, in addition to Core's `CopySafety`.
public enum PaywallCopyRules {
    /// Case-insensitive patterns that must never appear in paywall copy.
    public static let bannedPatterns: [(label: String, pattern: String)] = [
        // "countdown", "count-down", a timer, or a running clock such as 09:59 or 23:59:59.
        ("countdown", #"\bcount[\s-]?downs?\b|\btimers?\b|\b\d{1,2}:\d{2}(:\d{2})?\b"#),
        // "3 hours left", "2 days remaining", "time is running out".
        ("time left", #"\b\d+\s*(seconds?|secs?|minutes?|mins?|hours?|hrs?|days?)\s+(left|remaining|to\s+go)\b|\brunning\s+out\b"#),
        // "ends soon", "expires today", "ending in 3 …". A plain calendar date ("ends on 6 January") is fine.
        ("ends soon", #"\b(ends?|ending|expires?|expiring)\s+(soon|today|tonight|tomorrow|in\s+\d+)\b"#),
        // "50% off", "50 % discount", "percent off", "save 40%", "save €10".
        ("percent off", #"%\s*(off|discount)\b|\bpercent\s+(off|discount)\b|\bsav(e|ing)\s+(up\s+to\s+)?[€$£]?\s?\d"#),
        // Any discount framing at all: Formline sells at one plain price.
        ("discount", #"\b(discount(s|ed)?|sale|deals?|bargain|half[\s-]price|special\s+(offer|price))\b"#),
        ("limited time", #"\blimited[\s-]+(time|offer|period|availability)\b|\bfor\s+a\s+limited\b|\bwhile\s+(it|stocks?|supplies)\s+lasts?\b"#),
        ("only today", #"\b(only\s+(today|tonight|now|this\s+week)|(today|tonight|this\s+week)\s+only|last\s+chance|final\s+chance|one[\s-]time\s+offer|act\s+now|hurry|don['’]?t\s+miss|now\s+or\s+never)\b"#),
        // No weekly plan, and no weekly framing of a longer plan ("only €0.77 a week").
        ("weekly price", #"\bweekly\b|\bper\s+week\b|\b(a|each|every)\s+week\b|/\s?(wk|week)\b"#),
    ]

    /// Labels of every banned pattern found in `text`.
    public static func violations(in text: String) -> [String] {
        bannedPatterns.compactMap { entry in
            guard let regex = try? NSRegularExpression(pattern: entry.pattern, options: [.caseInsensitive]) else { return entry.label }
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            return regex.firstMatch(in: text, options: [], range: range) == nil ? nil : entry.label
        }
    }

    /// True when `text` uses none of the banned patterns.
    public static func isClean(_ text: String) -> Bool { violations(in: text).isEmpty }
}
