import Core
import Foundation

/// A "recorded clip" in the simulator: a JSON file holding a `PoseTrack` instead of video (contract B4).
/// File name convention: `<name>.formlineclip.json`.
///
/// **Format (version 1)** — a JSON object:
/// ```json
/// { "formatVersion": 1,
///   "track":   { …Core.PoseTrack… },
///   "capture": { …Core.CaptureMetadata… },        // optional
///   "profile": { …Core.RunnerProfile… },          // optional
///   "truth":   { …SyntheticGroundTruth… } }       // optional, synthetic clips only
/// ```
/// All nested objects use Swift's default `Codable` encoding with `JSONEncoder` defaults (dates as seconds since
/// 2001-01-01). A file that is a bare `PoseTrack` object (no wrapper) is also accepted and read as version 0,
/// so a recorder that only knows Core can write clips without this package.
public struct SyntheticClipFile: Codable, Sendable, Equatable {
    /// The version `encoded()` writes. Files with a higher version are rejected.
    public static let currentFormatVersion = 1
    /// `<name>.formlineclip.json`
    public static let fileExtension = "formlineclip.json"

    /// Why data could not be read as a clip.
    public enum ClipError: Error, Equatable, Sendable {
        /// The file was written by a newer version of the app.
        case unsupportedFormatVersion(Int)
        /// Neither a clip file nor a bare pose track.
        case notAClip
    }

    /// 1 for the wrapper format, 0 for a file that was a bare `PoseTrack`.
    public var formatVersion: Int
    /// The recorded pose track (what the detector delivered).
    public var track: PoseTrack
    /// How the clip was captured, when the writer knew.
    public var capture: CaptureMetadata?
    /// The runner the clip shows, when the writer knew.
    public var profile: RunnerProfile?
    /// Exact answers; only synthetic clips carry them.
    public var truth: SyntheticGroundTruth?

    /// A version-1 clip around any pose track.
    public init(track: PoseTrack, capture: CaptureMetadata? = nil, profile: RunnerProfile? = nil, truth: SyntheticGroundTruth? = nil) {
        formatVersion = Self.currentFormatVersion
        self.track = track
        self.capture = capture
        self.profile = profile
        self.truth = truth
    }

    /// The clip a synthetic run would have recorded: the delivered track with its metadata and ground truth.
    /// `coordinateDecimals` rounds keypoints (see `rounded(coordinateDecimals:confidenceDecimals:)`).
    public init(run: SyntheticRun, coordinateDecimals: Int? = nil) {
        self.init(track: run.track, capture: run.capture, profile: run.profile, truth: run.truth)
        if let coordinateDecimals {
            self = rounded(coordinateDecimals: coordinateDecimals, confidenceDecimals: 2)
        }
    }

    // MARK: Reading and writing

    /// Reads a clip from JSON: the wrapper object (version 1) or a bare `PoseTrack` (read as version 0).
    /// - Throws: `ClipError.unsupportedFormatVersion` for a newer or non-positive wrapper version,
    ///   `ClipError.notAClip` for anything else.
    public static func decode(_ data: Data) throws -> SyntheticClipFile {
        let decoder = JSONDecoder()
        if let file = try? decoder.decode(SyntheticClipFile.self, from: data) {
            guard file.formatVersion <= currentFormatVersion, file.formatVersion >= 1 else {
                throw ClipError.unsupportedFormatVersion(file.formatVersion)
            }
            return file
        }
        if let version = (try? decoder.decode(VersionProbe.self, from: data))?.formatVersion, version > currentFormatVersion {
            throw ClipError.unsupportedFormatVersion(version)
        }
        guard let track = try? decoder.decode(PoseTrack.self, from: data) else { throw ClipError.notAClip }
        var file = SyntheticClipFile(track: track)
        file.formatVersion = 0
        return file
    }

    /// Reads a clip file from disk (see `decode(_:)`).
    public static func read(from url: URL) throws -> SyntheticClipFile {
        try decode(Data(contentsOf: url))
    }

    /// Deterministic JSON: sorted keys, no pretty-printing.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    /// Writes `encoded()` to `url` atomically.
    public func write(to url: URL) throws {
        try encoded().write(to: url, options: .atomic)
    }

    /// `true` for names such as `run-3.formlineclip.json`.
    public static func isClipFileName(_ name: String) -> Bool {
        name.lowercased().hasSuffix("." + fileExtension)
    }

    // MARK: Size reduction

    /// A copy with keypoint coordinates rounded to `coordinateDecimals` decimal places and confidences to
    /// `confidenceDecimals`. One decimal (0.1 px) is far below detector noise and removes about 40 % of the bytes.
    /// Decimal counts are clamped to 0…12 (beyond that a `Double` pixel coordinate has nothing left to round).
    public func rounded(coordinateDecimals: Int, confidenceDecimals: Int) -> SyntheticClipFile {
        func round(_ value: Double, _ decimals: Int) -> Double {
            let factor = pow(10, Double(min(12, max(0, decimals))))
            let scaled = (value * factor).rounded()
            return scaled.isFinite ? scaled / factor : value
        }
        var copy = self
        copy.track.frames = track.frames.map { frame in
            PoseFrame(index: frame.index, timestamp: frame.timestamp, joints: frame.joints.mapValues {
                Keypoint(x: round($0.x, coordinateDecimals), y: round($0.y, coordinateDecimals), confidence: round($0.confidence, confidenceDecimals))
            })
        }
        return copy
    }

    private struct VersionProbe: Decodable {
        var formatVersion: Int
    }
}
