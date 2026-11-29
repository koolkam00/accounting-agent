import Core
import Foundation

/// Keeps session records and their media files in step. Use it instead of calling the repository and the media
/// store separately when deleting.
public struct SessionLibrary: Sendable {
    private let sessions: any SessionRepository
    private let media: MediaStore

    /// - Parameters:
    ///   - sessions: The repository that holds the session records.
    ///   - media: The media folder those records refer to.
    public init(sessions: any SessionRepository, media: MediaStore) {
        self.sessions = sessions
        self.media = media
    }

    /// Deletes a session and its video, pose track and thumbnail. The record goes first, so a failure half-way
    /// leaves orphaned files (cleaned up by `removeOrphanedMedia`) rather than a session with missing media.
    /// Returns false when no such session was stored.
    ///
    /// A session whose analysis can no longer be decoded can still be deleted: its files are then found by the
    /// naming rule (`<session id>.<extension>`) instead of through the record.
    @discardableResult
    public func delete(sessionID: UUID) async throws -> Bool {
        let files: [MediaFile]
        do {
            guard let session = try await sessions.session(id: sessionID) else { return false }
            files = session.mediaFiles
        } catch StoreError.corruptPayload {
            files = try await media.allFiles().filter { MediaFileNaming.sessionID(ofFileNamed: $0.name) == sessionID }
        }
        try await sessions.delete(id: sessionID)
        // A name the media store rejects cannot name a file inside it, so there is nothing to delete for it,
        // and it must not stop the session's other files from being deleted.
        try await media.delete(files.filter { (try? media.url(for: $0)) != nil })
        return true
    }

    /// Deletes only the video of a session and keeps its results, to free space.
    /// Throws `StoreError.recordNotFound` when the session is not stored.
    public func removeVideo(sessionID: UUID) async throws {
        guard var session = try await sessions.session(id: sessionID) else {
            throw StoreError.recordNotFound(.session, id: sessionID.uuidString)
        }
        guard let name = session.videoFileName else { return }
        session.videoFileName = nil
        try await sessions.update(session)
        try await media.delete(MediaFile(kind: .video, name: name))
    }

    /// Media files no stored session refers to.
    ///
    /// Two kinds of file are never reported:
    /// - files named after a session in `inProgressSessionIDs`: a clip that is still being analysed has files
    ///   before it has a record;
    /// - files of a stored session whose analysis cannot be decoded: the references come from
    ///   `SessionRepository.referencedMediaFiles()`, which reads the records without decoding them.
    ///
    /// Run a sweep only while no capture or import can start (for example at launch): a clip imported between
    /// the two reads this method makes would look like an orphan unless its session id was passed in.
    public func orphanedMedia(inProgressSessionIDs: Set<UUID> = []) async throws -> [MediaFile] {
        let referenced = try await sessions.referencedMediaFiles()
        return try await media.orphans(referenced: referenced).filter { file in
            guard let owner = MediaFileNaming.sessionID(ofFileNamed: file.name) else { return true }
            return !inProgressSessionIDs.contains(owner)
        }
    }

    /// Deletes the orphaned media files and returns them. See `orphanedMedia(inProgressSessionIDs:)` for what
    /// counts as an orphan and when it is safe to sweep.
    @discardableResult
    public func removeOrphanedMedia(inProgressSessionIDs: Set<UUID> = []) async throws -> [MediaFile] {
        let orphans = try await orphanedMedia(inProgressSessionIDs: inProgressSessionIDs)
        try await media.delete(orphans)
        return orphans
    }
}
