import Core
import Foundation

/// One thing the research says about a metric, in plain language, with the grade of that statement and the
/// studies behind it.
public struct EvidenceStatement: Codable, Sendable, Equatable {
    public var text: String
    /// Grade of this statement; `nil` for notes about how well the quantity can be measured.
    public var grade: EvidenceGrade?
    /// `EvidenceCitation.id` values.
    public var citations: [String]

    public init(text: String, grade: EvidenceGrade? = nil, citations: [String]) {
        self.text = text
        self.grade = grade
        self.citations = citations
    }
}

/// What the Evidence section of a metric's detail screen shows.
public struct EvidenceEntry: Codable, Sendable, Equatable {
    /// Plain-language summary.
    public var summary: String
    /// Grade(s) of the metric's reference band, as in the spec table (same as bands.json). Empty for metrics
    /// that are only described.
    public var grades: [EvidenceGrade]
    public var statements: [EvidenceStatement]

    public init(summary: String, grades: [EvidenceGrade], statements: [EvidenceStatement]) {
        self.summary = summary
        self.grades = grades
        self.statements = statements
    }

    /// Every citation id used by this entry, in first-use order, without repeats.
    public var citationIDs: [String] {
        var seen: Set<String> = []
        return statements.flatMap(\.citations).filter { seen.insert($0).inserted }
    }

    /// "B/C"; empty when there is no grade.
    public var gradeLabel: String { grades.map(\.rawValue).joined(separator: "/") }
}
