import Foundation

/// File names inside the media folder. A media file is named after its session, so a name never needs to be
/// invented and the owner of any file can be read off its name.
public enum MediaFileNaming {
    /// Multi-part extensions that must survive an import. Simulated clips are `*.formlineclip.json`.
    public static let compoundExtensions = ["formlineclip.json"]

    /// `<session id>.<extension>`, the extension taken from the source file (lowercased) or the kind's default.
    public static func fileName(sessionID: UUID, kind: MediaKind, sourceName: String?) -> String {
        "\(sessionID.uuidString).\(fileExtension(ofSourceNamed: sourceName) ?? kind.defaultFileExtension)"
    }

    /// The session a media file belongs to, read from its name; `nil` for a name this store did not create.
    public static func sessionID(ofFileNamed name: String) -> UUID? {
        guard let stem = name.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false).first else { return nil }
        return UUID(uuidString: String(stem))
    }

    /// A usable extension from a file name: letters and digits only, at most 16 characters.
    static func fileExtension(ofSourceNamed sourceName: String?) -> String? {
        guard let sourceName else { return nil }
        let lowercased = sourceName.lowercased()
        if let compound = compoundExtensions.first(where: { lowercased.hasSuffix("." + $0) }) { return compound }
        guard let dot = lowercased.lastIndex(of: "."), dot != lowercased.startIndex else { return nil }
        return sanitized(String(lowercased[lowercased.index(after: dot)...]))
    }

    /// Normalises an extension the caller supplied (leading dot allowed); `nil` when it is not usable.
    static func sanitized(_ fileExtension: String) -> String? {
        var candidate = fileExtension.lowercased()
        if candidate.hasPrefix(".") { candidate.removeFirst() }
        if compoundExtensions.contains(candidate) { return candidate }
        let isPlain = candidate.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 48 && scalar.value <= 57) || (scalar.value >= 97 && scalar.value <= 122)
        }
        return !candidate.isEmpty && candidate.count <= 16 && isPlain ? candidate : nil
    }

    /// A name is valid when it stays inside its folder: not empty, not hidden, no path separators.
    static func isValid(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\\") && !name.contains("\0")
    }
}
