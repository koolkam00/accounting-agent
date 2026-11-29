import Foundation

/// Small helpers for composing the strings VoiceOver reads.
public enum Sentences {
    /// Joins fragments into sentences: "Note" + "Pain" + "See a physio." → "Note. Pain. See a physio."
    /// Empty fragments are dropped; a fragment that already ends a sentence is left as it is.
    public static func join(_ fragments: [String]) -> String {
        fragments
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { fragment in
                guard let last = fragment.last else { return fragment }
                return ".!?:".contains(last) ? fragment : fragment + "."
            }
            .joined(separator: " ")
    }

    /// Joins fragments with commas, dropping empty ones: a short pause between facts.
    public static func list(_ fragments: [String]) -> String {
        fragments
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }
}
