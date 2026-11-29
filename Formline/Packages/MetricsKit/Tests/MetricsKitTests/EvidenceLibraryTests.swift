import Core
import Foundation
import FormlineResources
import XCTest
@testable import MetricsKit

final class EvidenceLibraryTests: XCTestCase {
    func testRealEvidenceFileDecodesAndValidates() throws {
        let library = try Fixtures.evidence()
        XCTAssertGreaterThanOrEqual(library.version, 1)
        XCTAssertGreaterThanOrEqual(library.citations.count, 12)
        XCTAssertEqual(Set(library.citations.map(\.id)).count, library.citations.count)
    }

    /// "for each MVP metric a plain-language summary, the evidence grade(s), and citations."
    func testEveryMVPMetricHasASummaryGradesAndCitations() throws {
        let library = try Fixtures.evidence()
        let catalog = try Fixtures.catalog()
        for metric in MetricID.mvpSideMetrics {
            let entry = try XCTUnwrap(library.entry(for: metric), "no evidence entry for \(metric.rawValue)")
            XCTAssertGreaterThan(entry.summary.count, 60, metric.rawValue)
            XCTAssertFalse(entry.statements.isEmpty, metric.rawValue)
            let citations = library.citations(for: metric)
            XCTAssertFalse(citations.isEmpty, "\(metric.rawValue) cites nothing")
            XCTAssertEqual(citations.count, entry.citationIDs.count, "every cited id resolves")
            // The grades are the ones of the band in bands.json: one source of truth for the spec table.
            XCTAssertEqual(entry.grades, catalog.entry(for: metric)?.grades, metric.rawValue)
            for statement in entry.statements {
                XCTAssertFalse(statement.citations.isEmpty, "an evidence statement without a source: \(statement.text)")
                XCTAssertEqual(library.citations(for: statement).count, statement.citations.count)
            }
        }
        XCTAssertNil(library.entry(for: .watchCadence))
    }

    /// The studies the spec names, with the bibliographic details checked against their PubMed records.
    func testNamedStudiesAreCitedCorrectly() throws {
        let library = try Fixtures.evidence()
        let heiderscheit = try XCTUnwrap(library.citation(id: "heiderscheit2011"))
        XCTAssertEqual(heiderscheit.authors, "Heiderscheit BC, Chumanov ES, Michalski MP, Wille CM, Ryan MB")
        XCTAssertEqual(heiderscheit.year, 2011)
        XCTAssertEqual(heiderscheit.title, "Effects of step rate manipulation on joint mechanics during running")
        XCTAssertEqual(heiderscheit.journal, "Medicine & Science in Sports & Exercise")
        XCTAssertEqual(heiderscheit.volume, "43")
        XCTAssertEqual(heiderscheit.pages, "296–302")
        XCTAssertEqual(heiderscheit.pmid, "20581720")
        XCTAssertTrue(library.citations(for: .cadence).contains(heiderscheit))

        let altman = try XCTUnwrap(library.citation(id: "altmanDavis2012"))
        XCTAssertEqual(altman.authors, "Altman AR, Davis IS")
        XCTAssertEqual(altman.year, 2012)
        XCTAssertEqual(altman.journal, "Gait & Posture")
        XCTAssertEqual(altman.shortForm, "Altman & Davis 2012")
        XCTAssertTrue(library.citations(for: .footStrikeAngle).contains(altman))

        let bramah = try XCTUnwrap(library.citation(id: "bramah2018"))
        XCTAssertEqual(bramah.authors, "Bramah C, Preece SJ, Gill N, Herrington L")
        XCTAssertEqual(bramah.year, 2018)
        XCTAssertEqual(bramah.journal, "The American Journal of Sports Medicine")
        XCTAssertEqual(bramah.shortForm, "Bramah et al. 2018")
        XCTAssertEqual(bramah.formatted,
                       "Bramah C, Preece SJ, Gill N, Herrington L (2018). Is there a pathological gait associated with common soft tissue running injuries? The American Journal of Sports Medicine, 46(12), 3023–3031.")
        XCTAssertTrue(library.citations(for: .kneeFlexionAtIC).contains(bramah))
        XCTAssertEqual(try XCTUnwrap(library.citation(id: "moore2016")).shortForm, "Moore 2016")
        XCTAssertEqual(try XCTUnwrap(library.citation(id: "deOliveira2019")).shortForm, "de Oliveira et al. 2019")
    }

    func testEveryCitationIsCompleteAndUsed() throws {
        let library = try Fixtures.evidence()
        let used = Set(MetricID.allCases.flatMap { library.entry(for: $0)?.citationIDs ?? [] })
        for citation in library.citations {
            XCTAssertTrue(used.contains(citation.id), "\(citation.id) is listed but never cited")
            XCTAssertTrue(citation.authors.contains(" "), citation.id)
            XCTAssertGreaterThan(citation.title.count, 20, citation.id)
            XCTAssertGreaterThanOrEqual(citation.year, 1980)
            XCTAssertLessThanOrEqual(citation.year, 2026)
            XCTAssertNotNil(citation.volume, citation.id)
            XCTAssertNotNil(citation.pages, citation.id)
            let pmid = try XCTUnwrap(citation.pmid, "\(citation.id): every citation was checked against PubMed and carries its identifier")
            XCTAssertTrue(pmid.allSatisfy(\.isNumber), citation.id)
            XCTAssertTrue(citation.formatted.hasSuffix("."))
        }
    }

    /// Summaries and statements are user-facing: copy lint. The S1 line and the S9 stance are in the data too.
    func testEvidenceCopy() throws {
        let library = try Fixtures.evidence()
        XCTAssertGreaterThan(library.allCopy.count, 40)
        for text in library.allCopy {
            XCTAssertEqual(CopySafety.violations(in: text), [], text)
            XCTAssertFalse(text.contains("180 spm"), text)
        }
        // Bibliographic records are shown too (titles as published); they must not trip the lint either.
        for citation in library.citations {
            XCTAssertEqual(CopySafety.violations(in: citation.formatted), [], citation.id)
        }
        let cadence = try XCTUnwrap(library.entry(for: .cadence))
        XCTAssertTrue(cadence.statements.contains { $0.grade == .a && $0.text.contains("5–10 %") && $0.citations.contains("heiderscheit2011") })
        XCTAssertTrue(cadence.summary.contains("never with one fixed number"))
        let strike = try XCTUnwrap(library.entry(for: .footStrikeAngle))
        XCTAssertTrue(strike.summary.contains("No pattern is correct"))
        XCTAssertEqual(strike.grades, [.a])
        XCTAssertEqual(strike.gradeLabel, "A")
        XCTAssertEqual(try XCTUnwrap(library.entry(for: .footLandingDistance)).gradeLabel, "B/C")
    }

    // MARK: - Typed errors

    private func tree() throws -> [String: Any] {
        try XCTUnwrap(try JSONSerialization.jsonObject(with: FormlineResources.data(for: .evidence)) as? [String: Any])
    }

    private func decodeError(_ tree: [String: Any], file: StaticString = #filePath, line: UInt = #line) throws -> EvidenceLibraryError? {
        do {
            _ = try EvidenceLibrary.decode(try JSONSerialization.data(withJSONObject: tree))
            XCTFail("expected the library to be rejected", file: file, line: line)
            return nil
        } catch let error as EvidenceLibraryError {
            return error
        }
    }

    func testDefectsAreTypedErrors() throws {
        var unknownKey = try tree()
        var metrics = try XCTUnwrap(unknownKey["metrics"] as? [String: Any])
        metrics["S99"] = metrics["S1"]
        unknownKey["metrics"] = metrics
        XCTAssertEqual(try decodeError(unknownKey), .unknownMetricKey("S99"))

        var missing = try tree()
        metrics = try XCTUnwrap(missing["metrics"] as? [String: Any])
        metrics["S6"] = nil
        missing["metrics"] = metrics
        XCTAssertEqual(try decodeError(missing), .missingMetric(.trunkLean))

        var invented = try tree()
        metrics = try XCTUnwrap(invented["metrics"] as? [String: Any])
        var entry = try XCTUnwrap(metrics["S1"] as? [String: Any])
        entry["statements"] = [["text": "Something nobody showed.", "citations": ["nobody2099"]]]
        metrics["S1"] = entry
        invented["metrics"] = metrics
        XCTAssertEqual(try decodeError(invented), .unknownCitation(.cadence, "nobody2099"), "a statement cannot cite a study that is not in the library")

        var duplicate = try tree()
        var citations = try XCTUnwrap(duplicate["citations"] as? [[String: Any]])
        citations.append(citations[0])
        duplicate["citations"] = citations
        XCTAssertEqual(try decodeError(duplicate), .duplicateCitation("heiderscheit2011"))

        var incomplete = try tree()
        citations = try XCTUnwrap(incomplete["citations"] as? [[String: Any]])
        citations[0]["journal"] = " "
        incomplete["citations"] = citations
        XCTAssertEqual(try decodeError(incomplete), .incompleteCitation("heiderscheit2011"))

        var empty = try tree()
        metrics = try XCTUnwrap(empty["metrics"] as? [String: Any])
        entry = try XCTUnwrap(metrics["S2"] as? [String: Any])
        entry["summary"] = ""
        metrics["S2"] = entry
        empty["metrics"] = metrics
        XCTAssertEqual(try decodeError(empty), .emptyText(.footLandingDistance))

        var version = try tree()
        version["version"] = 0
        XCTAssertEqual(try decodeError(version), .invalidVersion(0))

        XCTAssertThrowsError(try EvidenceLibrary.decode(Data(#"{ "version": 0, "placeholder": true }"#.utf8))) { error in
            guard case EvidenceLibraryError.malformed = error else {
                XCTFail("expected .malformed, got \(error)")
                return
            }
        }
    }

    func testRoundTrip() throws {
        let library = try Fixtures.evidence()
        XCTAssertEqual(try EvidenceLibrary.decode(JSONEncoder().encode(library)), library)
    }
}
