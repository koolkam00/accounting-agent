import Core
import Foundation

/// Why `evidence.json` was rejected.
public enum EvidenceLibraryError: Error, Equatable, Sendable, CustomStringConvertible {
    case malformed(String)
    case invalidVersion(Int)
    /// A key under `metrics` is not a `MetricID` raw value.
    case unknownMetricKey(String)
    /// An MVP side-view metric has no entry.
    case missingMetric(MetricID)
    /// Two citations share an id.
    case duplicateCitation(String)
    /// A citation without authors, title or journal, or with an implausible year.
    case incompleteCitation(String)
    /// A statement refers to a citation that is not in the library.
    case unknownCitation(MetricID, String)
    /// An entry without a summary, or a statement without text.
    case emptyText(MetricID)
    /// More than two grades, or a repeated grade.
    case invalidGrades(MetricID)

    public var description: String {
        switch self {
        case .malformed(let detail): "evidence.json is malformed: \(detail)"
        case .invalidVersion(let version): "evidence.json version \(version) is not usable (must be 1 or greater)"
        case .unknownMetricKey(let key): "evidence.json has an entry for an unknown metric key \"\(key)\""
        case .missingMetric(let metric): "evidence.json has no entry for \(metric.rawValue)"
        case .duplicateCitation(let id): "evidence.json lists the citation \"\(id)\" twice"
        case .incompleteCitation(let id): "evidence.json citation \"\(id)\" is incomplete"
        case .unknownCitation(let metric, let id): "evidence.json entry \(metric.rawValue) refers to an unknown citation \"\(id)\""
        case .emptyText(let metric): "evidence.json entry \(metric.rawValue) has an empty summary or statement"
        case .invalidGrades(let metric): "evidence.json entry \(metric.rawValue) has invalid evidence grades"
        }
    }
}
