import Core
import Foundation

/// Plain-language evidence summaries, grades and citations per metric, decoded from
/// `Resources/Evidence/evidence.json`.
public struct EvidenceLibrary: Codable, Sendable, Equatable {
    public var version: Int
    public var citations: [EvidenceCitation]
    public var metrics: [MetricID: EvidenceEntry]

    public init(version: Int, citations: [EvidenceCitation], metrics: [MetricID: EvidenceEntry]) {
        self.version = version
        self.citations = citations
        self.metrics = metrics
    }

    /// Decodes and validates `evidence.json`.
    public static func decode(_ data: Data) throws -> EvidenceLibrary {
        let library: EvidenceLibrary
        do {
            library = try JSONDecoder().decode(EvidenceLibrary.self, from: data)
        } catch let error as EvidenceLibraryError {
            throw error
        } catch {
            throw EvidenceLibraryError.malformed(String(describing: error))
        }
        try library.validate()
        return library
    }

    private enum CodingKeys: String, CodingKey {
        case version
        case citations
        case metrics
    }

    /// Decodes the JSON shape. An unknown key under `metrics` throws `EvidenceLibraryError.unknownMetricKey`.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        citations = try container.decode([EvidenceCitation].self, forKey: .citations)
        let rows = try container.decode([String: EvidenceEntry].self, forKey: .metrics)
        var decoded: [MetricID: EvidenceEntry] = [:]
        for key in rows.keys.sorted() {
            guard let metric = MetricID(rawValue: key) else { throw EvidenceLibraryError.unknownMetricKey(key) }
            decoded[metric] = rows[key]
        }
        metrics = decoded
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encode(citations, forKey: .citations)
        var rows: [String: EvidenceEntry] = [:]
        for (metric, entry) in metrics { rows[metric.rawValue] = entry }
        try container.encode(rows, forKey: .metrics)
    }

    /// Every MVP side-view quantity must have an entry.
    public static var requiredMetrics: [MetricID] { MetricID.mvpSideMetrics }

    /// Checks versions, citations, required entries and that every cited id exists. Throws the first problem.
    public func validate() throws {
        guard version >= 1 else { throw EvidenceLibraryError.invalidVersion(version) }
        var known: Set<String> = []
        for citation in citations {
            guard known.insert(citation.id).inserted else { throw EvidenceLibraryError.duplicateCitation(citation.id) }
            let fields = [citation.id, citation.authors, citation.title, citation.journal]
            guard fields.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
                  citation.year >= 1900, citation.year <= 2100 else { throw EvidenceLibraryError.incompleteCitation(citation.id) }
        }
        for metric in Self.requiredMetrics where metrics[metric] == nil {
            throw EvidenceLibraryError.missingMetric(metric)
        }
        for metric in MetricID.allCases {
            guard let entry = metrics[metric] else { continue }
            let texts = [entry.summary] + entry.statements.map(\.text)
            guard texts.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
                throw EvidenceLibraryError.emptyText(metric)
            }
            guard entry.grades.count <= 2, Set(entry.grades).count == entry.grades.count else {
                throw EvidenceLibraryError.invalidGrades(metric)
            }
            for id in entry.citationIDs where !known.contains(id) {
                throw EvidenceLibraryError.unknownCitation(metric, id)
            }
        }
    }

    /// The evidence entry for a metric; `nil` when the library has none.
    public func entry(for metric: MetricID) -> EvidenceEntry? { metrics[metric] }

    /// A study by its key.
    public func citation(id: String) -> EvidenceCitation? {
        citations.first { $0.id == id }
    }

    /// The studies behind a metric's entry, in first-use order.
    public func citations(for metric: MetricID) -> [EvidenceCitation] {
        (metrics[metric]?.citationIDs ?? []).compactMap { citation(id: $0) }
    }

    /// The studies behind one statement.
    public func citations(for statement: EvidenceStatement) -> [EvidenceCitation] {
        statement.citations.compactMap { citation(id: $0) }
    }

    /// Every user-facing string in the library (summaries and statements; not the bibliographic records).
    public var allCopy: [String] {
        MetricID.allCases.flatMap { metric -> [String] in
            guard let entry = metrics[metric] else { return [] }
            return [entry.summary] + entry.statements.map(\.text)
        }
    }
}
