import Core
import Foundation

/// The simulator's "recorded clip": a JSON file holding a `PoseTrack` instead of video (contract B4).
///
/// This is the writer side of TestSupport's `SyntheticClipFile`, kept identical in format so either can read the
/// other's files. CaptureKit's library target may depend on Core only, so the few lines live here too.
///
/// **Format (version 1)** — a JSON object with sorted keys and `JSONEncoder` defaults:
/// ```json
/// { "formatVersion": 1, "track": { …Core.PoseTrack… }, "capture": { …Core.CaptureMetadata… } }
/// ```
/// `capture` is optional and left out when `nil`. File name convention: `<name>.formlineclip.json`.
public struct PoseClipFile: Codable, Sendable, Equatable {
    public static let currentFormatVersion = 1
    /// `<name>.formlineclip.json`
    public static let fileExtension = "formlineclip.json"

    public var formatVersion: Int
    public var track: PoseTrack
    public var capture: CaptureMetadata?

    public init(track: PoseTrack, capture: CaptureMetadata? = nil) {
        formatVersion = Self.currentFormatVersion
        self.track = track
        self.capture = capture
    }

    /// Deterministic JSON: sorted keys, no pretty-printing.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    public func write(to url: URL) throws {
        try encoded().write(to: url, options: .atomic)
    }

    public static func decode(_ data: Data) throws -> PoseClipFile {
        try JSONDecoder().decode(PoseClipFile.self, from: data)
    }

    public static func read(from url: URL) throws -> PoseClipFile {
        try decode(Data(contentsOf: url))
    }

    /// `true` for names such as `run-3.formlineclip.json`.
    public static func isClipFileName(_ name: String) -> Bool {
        name.lowercased().hasSuffix("." + fileExtension)
    }
}
