import Core
import Foundation

/// Decides whether text written by a language model may be shown. Pure, so it is tested without a model.
///
/// Generated text must pass `CopySafety` and the coaching copy rules, stay short, and contain no number that
/// was not already in the templated summary. Anything else is discarded in favour of the template.
public struct GeneratedSummaryValidator: Sendable {
    public enum Rejection: String, Sendable, Equatable, CaseIterable {
        case empty
        case tooLong
        /// A `CopySafety` or coaching copy rule was broken.
        case unsafeCopy
        /// A number appears that is not in the source text.
        case inventedNumber
    }

    public let maximumCharacters: Int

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
        return rejections
    }

    public func accepts(_ text: String, groundedIn source: [String]) -> Bool {
        rejections(for: text, groundedIn: source).isEmpty
    }

    /// Every number in `text` as written, with a decimal comma read as a point: "8,4 cm" → ["8.4"].
    public static func numbers(in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"\d+(?:[.,]\d+)?"#) else { return [] }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, options: [], range: range).compactMap { match in
            Range(match.range, in: text).map { String(text[$0]).replacing(",", with: ".") }
        }
    }
}
