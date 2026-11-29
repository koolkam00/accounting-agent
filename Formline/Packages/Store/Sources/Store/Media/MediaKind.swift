import Core
import Foundation

/// The three kinds of file kept for a session. Each kind has its own folder under the media root.
public enum MediaKind: String, Codable, Sendable, CaseIterable {
    /// The recorded or imported clip (in simulated mode: a JSON-encoded pose track standing in for the video).
    case video
    /// JSON sidecar with the pose track of the clip.
    case poseTrack
    /// Small preview image taken from the clip.
    case thumbnail

    /// Name of the kind's folder under the media root.
    public var directoryName: String {
        switch self {
        case .video: "Videos"
        case .poseTrack: "PoseTracks"
        case .thumbnail: "Thumbnails"
        }
    }

    /// Used when an imported file has no usable extension.
    public var defaultFileExtension: String {
        switch self {
        case .video: "mov"
        case .poseTrack: "json"
        case .thumbnail: "jpg"
        }
    }

    /// The record kind whose rules govern the file. A thumbnail is a frame of the video, so it follows the video.
    public var recordKind: RecordKind {
        switch self {
        case .video, .thumbnail: .sessionVideo
        case .poseTrack: .poseTrack
        }
    }
}

/// One file in the media folder: its kind (folder) and its name.
public struct MediaFile: Codable, Sendable, Hashable, Comparable {
    /// Which folder the file is in.
    public var kind: MediaKind
    /// The file name alone, never a path.
    public var name: String

    /// Names a file. Nothing is checked here; `MediaStore` rejects a name that would leave its folder.
    public init(kind: MediaKind, name: String) {
        self.kind = kind
        self.name = name
    }

    /// Orders by folder, then by name, so a list of files reads like a directory listing.
    public static func < (lhs: MediaFile, rhs: MediaFile) -> Bool {
        if lhs.kind != rhs.kind { return lhs.kind.directoryName < rhs.kind.directoryName }
        return lhs.name < rhs.name
    }

    /// The files behind the three name columns of a session, in video, pose track, thumbnail order.
    /// One place for the rule, so a decoded `StoredSession` and an undecoded stored row cannot disagree.
    static func files(videoFileName: String?, poseTrackFileName: String?, thumbnailFileName: String?) -> [MediaFile] {
        var files: [MediaFile] = []
        if let videoFileName { files.append(MediaFile(kind: .video, name: videoFileName)) }
        if let poseTrackFileName { files.append(MediaFile(kind: .poseTrack, name: poseTrackFileName)) }
        if let thumbnailFileName { files.append(MediaFile(kind: .thumbnail, name: thumbnailFileName)) }
        return files
    }
}

/// Whether importing takes the file (recorder output in a temporary folder) or leaves the original in place.
public enum MediaImportMode: String, Sendable, CaseIterable {
    case move
    case copy
}

/// Privacy settings of the media folder. Both are applied on iOS only.
public struct MediaStoreConfiguration: Sendable, Equatable {
    /// Data-protection class of the media folders and files.
    public var protection: MediaFileProtection
    /// Keep the media folder out of device backups. Videos never leave the phone unless the runner shares them.
    public var excludesFromBackup: Bool

    /// The defaults are the privacy-preserving choice: protected, and out of backups.
    public init(protection: MediaFileProtection = .completeUnlessOpen, excludesFromBackup: Bool = true) {
        self.protection = protection
        self.excludesFromBackup = excludesFromBackup
    }
}
