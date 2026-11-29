import Core
import Foundation
@testable import Store

/// Test double for `SessionRepository` that behaves like a store holding rows it can no longer decode, which is
/// what the SwiftData repository does after a payload has become unreadable: such a session is missing from
/// lists, throws `corruptPayload` when read by id, but is still stored, counted, deletable, and still owns its
/// media files.
actor ScriptedSessionRepository: SessionRepository {
    private let readable = InMemorySessionRepository()
    private var undecodable: [UUID: [MediaFile]] = [:]
    private var onDeleteAll: (@Sendable () async -> Void)?

    /// Adds a stored session whose analysis cannot be decoded.
    func addUndecodableSession(id: UUID, mediaFiles: [MediaFile]) {
        undecodable[id] = mediaFiles
    }

    /// Runs just before `deleteAll` empties the repository.
    func setOnDeleteAll(_ action: @escaping @Sendable () async -> Void) {
        onDeleteAll = action
    }

    func save(_ session: StoredSession) async {
        undecodable[session.id] = nil
        await readable.save(session)
    }

    func update(_ session: StoredSession) async throws {
        try await readable.update(session)
    }

    func session(id: UUID) async throws -> StoredSession? {
        if undecodable[id] != nil { throw StoreError.corruptPayload(.session, id: id.uuidString) }
        return await readable.session(id: id)
    }

    func sessions(matching query: SessionQuery) async -> [StoredSession] {
        await readable.sessions(matching: query)
    }

    func referencedMediaFiles() async -> Set<MediaFile> {
        await readable.referencedMediaFiles().union(undecodable.values.flatMap { $0 })
    }

    func delete(id: UUID) async -> Bool {
        if undecodable.removeValue(forKey: id) != nil { return true }
        return await readable.delete(id: id)
    }

    func recordCounts() async -> [RecordKind: Int] {
        [.session: (await readable.recordCounts()[.session] ?? 0) + undecodable.count]
    }

    func deleteAll() async {
        await onDeleteAll?()
        undecodable.removeAll()
        await readable.deleteAll()
    }
}
