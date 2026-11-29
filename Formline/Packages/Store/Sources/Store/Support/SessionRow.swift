import Core
import Foundation

/// A stored session flattened into the columns of the main store: the analysis as one JSON payload plus the few
/// values that are copied out of it so the database can sort and filter without decoding.
/// Plain values, so the mapping is tested on every platform; the SwiftData entity only copies these fields.
struct SessionRow: Equatable, Sendable {
    var sessionID: UUID
    /// Copied from `analysis.capture.capturedAt` (sort key).
    var capturedAt: Date
    /// Copied from `analysis.capture.view` (filter).
    var viewRaw: String
    /// Copied from `analysis.capture.environment` (filter).
    var environmentRaw: String
    var isArchived: Bool
    var videoFileName: String?
    var poseTrackFileName: String?
    var thumbnailFileName: String?
    var note: String?
    /// JSON-encoded `SessionAnalysis`.
    var analysisPayload: Data

    init(sessionID: UUID, capturedAt: Date, viewRaw: String, environmentRaw: String, isArchived: Bool, videoFileName: String?,
         poseTrackFileName: String?, thumbnailFileName: String?, note: String?, analysisPayload: Data) {
        self.sessionID = sessionID
        self.capturedAt = capturedAt
        self.viewRaw = viewRaw
        self.environmentRaw = environmentRaw
        self.isArchived = isArchived
        self.videoFileName = videoFileName
        self.poseTrackFileName = poseTrackFileName
        self.thumbnailFileName = thumbnailFileName
        self.note = note
        self.analysisPayload = analysisPayload
    }

    init(_ session: StoredSession) throws {
        self.init(sessionID: session.id, capturedAt: session.capturedAt, viewRaw: session.view.rawValue,
                  environmentRaw: session.environment.rawValue, isArchived: session.isArchived,
                  videoFileName: session.videoFileName, poseTrackFileName: session.poseTrackFileName,
                  thumbnailFileName: session.thumbnailFileName, note: session.note,
                  analysisPayload: try PayloadCoding.encode(session.analysis))
    }

    /// The media files the row refers to. Read from the name columns only, so it also works for a row whose
    /// payload can no longer be decoded: such a session still owns its files.
    var mediaFiles: [MediaFile] {
        MediaFile.files(videoFileName: videoFileName, poseTrackFileName: poseTrackFileName, thumbnailFileName: thumbnailFileName)
    }

    /// Rebuilds the session. The payload is the source of truth; the copied columns are only an index.
    func storedSession() throws -> StoredSession {
        let analysis = try PayloadCoding.decode(SessionAnalysis.self, from: analysisPayload, kind: .session, id: sessionID.uuidString)
        return StoredSession(analysis: analysis, videoFileName: videoFileName, poseTrackFileName: poseTrackFileName,
                             thumbnailFileName: thumbnailFileName, note: note, isArchived: isArchived)
    }
}
