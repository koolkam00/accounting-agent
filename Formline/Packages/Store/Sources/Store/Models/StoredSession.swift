import Core
import Foundation

/// One analysed clip as Formline keeps it: the analysis, the names of its media files, and what the runner
/// added afterwards. Media are referenced by file name only; `MediaStore` turns a name into a URL.
public struct StoredSession: Codable, Sendable, Equatable, Identifiable {
    public var analysis: SessionAnalysis
    /// The recorded or imported clip. `nil` once the runner removed the video but kept the results.
    public var videoFileName: String?
    /// JSON sidecar with the smoothed pose track, used for video review overlays.
    public var poseTrackFileName: String?
    public var thumbnailFileName: String?
    /// Free text the runner typed.
    public var note: String?
    /// Hidden from history but not deleted.
    public var isArchived: Bool

    public init(analysis: SessionAnalysis, videoFileName: String? = nil, poseTrackFileName: String? = nil,
                thumbnailFileName: String? = nil, note: String? = nil, isArchived: Bool = false) {
        self.analysis = analysis
        self.videoFileName = videoFileName
        self.poseTrackFileName = poseTrackFileName
        self.thumbnailFileName = thumbnailFileName
        self.note = note
        self.isArchived = isArchived
    }

    /// Same as the analysis id.
    public var id: UUID { analysis.id }
    /// When the clip was filmed. History is ordered by this, so re-analysing a clip does not move it.
    public var capturedAt: Date { analysis.capture.capturedAt }
    public var view: CameraView { analysis.capture.view }
    public var environment: CaptureEnvironment { analysis.capture.environment }
    public var shoeID: UUID? { analysis.capture.shoeID }

    /// The media files this session refers to.
    public var mediaFiles: [MediaFile] {
        var files: [MediaFile] = []
        if let videoFileName { files.append(MediaFile(kind: .video, name: videoFileName)) }
        if let poseTrackFileName { files.append(MediaFile(kind: .poseTrack, name: poseTrackFileName)) }
        if let thumbnailFileName { files.append(MediaFile(kind: .thumbnail, name: thumbnailFileName)) }
        return files
    }

    /// History order: newest capture first; ties broken by newest analysis, then by id so the order is stable.
    public static func isOrderedNewestFirst(_ lhs: StoredSession, _ rhs: StoredSession) -> Bool {
        if lhs.capturedAt != rhs.capturedAt { return lhs.capturedAt > rhs.capturedAt }
        if lhs.analysis.createdAt != rhs.analysis.createdAt { return lhs.analysis.createdAt > rhs.analysis.createdAt }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}
