import Core
import Foundation

/// Decides whether text written by a language model may be shown. Pure, so it is tested without a model.
///
/// Generated text must pass `CopySafety` and the coaching copy rules, stay short, contain no number that was
/// not already in the templated summary, and state the same confidence tiers as the templated summary.
/// Anything else is discarded in favour of the template.
public struct GeneratedSummaryValidator: Sendable {
    /// Why generated text was discarded.
    public enum Rejection: String, Sendable, Equatable, CaseIterable {
        /// Nothing but whitespace.
        case empty
        /// Longer than `maximumCharacters`.
        case tooLong
        /// A `CopySafety` or coaching copy rule was broken.
        case unsafeCopy
        /// A number appears that is not in the source text.
        case inventedNumber
        /// The confidence statements differ from the source text: one was dropped ("Medium confidence" is
        /// gone) or one was added. Spec: every number carries its confidence tier.
        case changedConfidence
    }

    /// Generated text longer than this is discarded.
    public let maximumCharacters: Int

    /// Creates a validator. The default allows about four sentences.
    public init(maximumCharacters: Int = 700) {
        self.maximumCharacters = maximumCharacters
    }

    /// Every reason `text` may not be shown. Empty means it is acceptable.
    public func rejections(for text: String, groundedIn source: [String]) -> [Rejection] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [.empty] }
        var rejections: [Rejection] = []
        if trimmed.count > maximumCharacters { rejections.append(.tooLong) }
        if !CoachingCopyLint.isClean(trimmed) { rejections.append(.unsafeCopy) }
        let allowed = Set(source.flatMap(Self.numbers(in:)))
        if !Set(Self.numbers(in: trimmed)).isSubset(of: allowed) { rejections.append(.inventedNumber) }
        if Set(Self.confidenceStatements(in: trimmed)) != Set(source.flatMap(Self.confidenceStatements(in:))) {
            rejections.append(.changedConfidence)
        }
        return rejections
    }

    /// True when `text` may be shown.
    public func accepts(_ text: String, groundedIn source: [String]) -> Bool {
        rejections(for: text, groundedIn: source).isEmpty
    }

    /// Every number in `text` as written, with a decimal comma read as a point: "8,4 cm" → ["8.4"].
    ///
    /// A minus sign directly in front of the digits belongs to the number ("−3°" → ["−3"]), so a rewrite that
    /// drops or adds a sign counts as a new number. A hyphen or minus that follows a digit or a letter is a
    /// range or a compound word, not a sign: "163-170" → ["163", "170"].
    public static func numbers(in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"\d+(?:[.,]\d+)?"#) else { return [] }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, options: [], range: range).compactMap { match in
            guard let found = Range(match.range, in: text) else { return nil }
            let digits = String(text[found]).replacing(",", with: ".")
            return isNegative(numberAt: found.lowerBound, in: text) ? Self.minusSign + digits : digits
        }
    }

    /// The confidence tiers stated in `text`, lowercased: "Medium confidence." → ["medium confidence"].
    public static func confidenceStatements(in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"\b(high|medium|low) confidence\b"#, options: [.caseInsensitive]) else { return [] }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, options: [], range: range).compactMap { match in
            Range(match.range, in: text).map { text[$0].lowercased() }
        }
    }

    /// U+2212, the minus sign Core's `NumberText` writes.
    static let minusSign = "\u{2212}"

    private static func isNegative(numberAt index: String.Index, in text: String) -> Bool {
        guard index > text.startIndex else { return false }
        let signIndex = text.index(before: index)
        guard text[signIndex] == "\u{2212}" || text[signIndex] == "-" else { return false }
        guard signIndex > text.startIndex else { return true }
        let previous = text[text.index(before: signIndex)]
        return !(previous.isNumber || previous.isLetter)
    }
}
