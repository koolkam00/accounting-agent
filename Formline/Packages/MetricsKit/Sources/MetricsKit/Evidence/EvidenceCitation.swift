import Core
import Foundation

/// A published study. Every citation in `evidence.json` was checked against its PubMed record
/// (authors, year, title, journal, volume, pages) before it was added.
public struct EvidenceCitation: Codable, Sendable, Equatable, Identifiable {
    /// Short key used by statements, e.g. "heiderscheit2011".
    public var id: String
    /// Authors as indexed, e.g. "Heiderscheit BC, Chumanov ES, Michalski MP, Wille CM, Ryan MB".
    public var authors: String
    public var year: Int
    public var title: String
    public var journal: String
    public var volume: String?
    public var issue: String?
    public var pages: String?
    public var doi: String?
    /// PubMed identifier.
    public var pmid: String?

    public init(id: String, authors: String, year: Int, title: String, journal: String, volume: String? = nil,
                issue: String? = nil, pages: String? = nil, doi: String? = nil, pmid: String? = nil) {
        self.id = id
        self.authors = authors
        self.year = year
        self.title = title
        self.journal = journal
        self.volume = volume
        self.issue = issue
        self.pages = pages
        self.doi = doi
        self.pmid = pmid
    }

    /// "Heiderscheit BC, … (2011). Title. Journal, 43(2), 296–302."
    public var formatted: String {
        var text = "\(authors) (\(year)). \(title)"
        if let last = title.last, !".?!".contains(last) { text += "." }
        text += " \(journal)"
        if let volume {
            text += ", \(volume)"
            if let issue { text += "(\(issue))" }
        }
        if let pages { text += ", \(pages)" }
        return text + "."
    }

    /// "Heiderscheit et al. 2011", "Altman & Davis 2012", "Moore 2016".
    public var shortForm: String {
        let surnames = authors.split(separator: ",").map { author -> String in
            let words = author.split(separator: " ")
            // Drop trailing initials ("Heiderscheit BC" → "Heiderscheit", "de Oliveira FCL" → "de Oliveira").
            let kept = words.count > 1 ? words.dropLast() : words[...]
            return kept.joined(separator: " ")
        }
        switch surnames.count {
        case 0: return "\(year)"
        case 1: return "\(surnames[0]) \(year)"
        case 2: return "\(surnames[0]) & \(surnames[1]) \(year)"
        default: return "\(surnames[0]) et al. \(year)"
        }
    }
}
