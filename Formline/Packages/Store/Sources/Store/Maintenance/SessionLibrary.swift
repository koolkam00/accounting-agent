import Core
import Foundation

/// Keeps session records and their media files in step. Use it instead of calling the repository and the media
/// store separately when deleting.
public struct SessionLibrary: Sendable {
    private let sessions: any SessionRepository
    private let media: MediaStore

    public init(sessions: any SessionRepository, media: MediaStore) {
        self.sessions = sessions
        self.media = media
    }

    /// Deletes a session and its video, pose track and thumbnail. The record goes first, so a failure half-way
    /// leaves orphaned files (cleaned up by `removeOrphanedMedia`) rather than a session with missing media.
    /// Returns false when no such session was stored.
    @discardableResult
    public func delete(sessionID: UUID) async throws -> Bool {
        guard let session = try await sessions.session(id: sessionID) else { return false }
        try await sessions.delete(id: sessionID)
        try await media.delete(session.mediaFiles)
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

    /// Media files no stored session refers to. Files named after a session in `inProgressSessionIDs` are never
    /// reported: a clip that is still being analysed has files before it has a record.
    public func orphanedMedia(inProgressSessionIDs: Set<UUID> = []) async throws -> [MediaFile] {
        let referenced = Set(try await sessions.allSessions().flatMap(\.mediaFiles))
        return try await media.orphans(referenced: referenced).filter { file in
            guard let owner = MediaFileNaming.sessionID(ofFileNamed: file.name) else { return true }
            return !inProgressSessionIDs.contains(owner)
        }
    }

    /// Deletes the orphaned media files and returns them.
    @discardableResult
    public func removeOrphanedMedia(inProgressSessionIDs: Set<UUID> = []) async throws -> [MediaFile] {
        let orphans = try await orphanedMedia(inProgressSessionIDs: inProgressSessionIDs)
        try await media.delete(orphans)
        return orphans
    }
}
