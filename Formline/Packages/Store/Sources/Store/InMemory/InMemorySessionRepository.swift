import Core
import Foundation

/// `SessionRepository` that keeps everything in memory. Used by Linux tests, previews, UI tests and simulated mode.
public actor InMemorySessionRepository: SessionRepository {
    private var storage: [UUID: StoredSession]

    /// Starts with `sessions`; when two share an id the later one wins.
    public init(sessions: [StoredSession] = []) {
        storage = Dictionary(sessions.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
    }

    public func save(_ session: StoredSession) {
        storage[session.id] = session
    }

    public func update(_ session: StoredSession) throws {
        guard storage[session.id] != nil else {
            throw StoreError.recordNotFound(.session, id: session.id.uuidString)
        }
        storage[session.id] = session
    }

    public func session(id: UUID) -> StoredSession? {
        storage[id]
    }

    public func sessions(matching query: SessionQuery) -> [StoredSession] {
        query.apply(to: Array(storage.values))
    }

    public func referencedMediaFiles() -> Set<MediaFile> {
        Set(storage.values.flatMap(\.mediaFiles))
    }

    @discardableResult
    public func delete(id: UUID) -> Bool {
        storage.removeValue(forKey: id) != nil
    }

    public func recordCounts() -> [RecordKind: Int] {
        [.session: storage.count]
    }

    public func deleteAll() {
        storage.removeAll()
    }
}
