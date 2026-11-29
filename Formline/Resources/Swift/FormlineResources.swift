import Foundation

/// Bundled data files. Returns raw `Data`; the owning package decodes it.
public enum FormlineResources {
    public enum File: String, CaseIterable, Sendable {
        /// Reference bands, evidence grades, MDC priors (decoded by MetricsKit).
        case bands
        /// Citations and plain-language summaries (decoded by MetricsKit).
        case evidence
        /// Drill library (decoded by Coaching).
        case drills

        var directory: String {
            switch self {
            case .bands: "Bands"
            case .evidence: "Evidence"
            case .drills: "Drills"
            }
        }
    }

    public enum ResourceError: Error, Equatable {
        case missing(String)
    }

    public static var bundle: Bundle { .module }

    public static func url(for file: File) throws -> URL {
        guard let url = Bundle.module.url(forResource: file.rawValue, withExtension: "json", subdirectory: file.directory) else {
            throw ResourceError.missing("\(file.directory)/\(file.rawValue).json")
        }
        return url
    }

    public static func data(for file: File) throws -> Data {
        try Data(contentsOf: url(for: file))
    }

    /// `Fixtures/<name>.json`
    public static func fixtureURL(named name: String) throws -> URL {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures") else {
            throw ResourceError.missing("Fixtures/\(name).json")
        }
        return url
    }

    public static func fixtureData(named name: String) throws -> Data {
        try Data(contentsOf: fixtureURL(named: name))
    }

    /// Base names of every JSON fixture, sorted.
    public static func fixtureNames() -> [String] {
        guard let directory = Bundle.module.resourceURL?.appendingPathComponent("Fixtures", isDirectory: true),
              let urls = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return [] }
        return urls.filter { $0.pathExtension == "json" }.map { $0.deletingPathExtension().lastPathComponent }.sorted()
    }
}
