#if canImport(SwiftData)
import Core
import Foundation
import SwiftData

/// `SessionRepository` on the main SwiftData store. Model objects never leave this actor; callers get values.
@ModelActor
actor SwiftDataSessionRepository: SessionRepository {
    private let log = Log(category: "Store.Sessions")

    func save(_ session: StoredSession) throws {
        let row = try SessionRow(session)
        if let existing = try entity(id: session.id) {
            existing.apply(row)
        } else {
            modelContext.insert(SessionEntity(row))
        }
        try modelContext.saveOrRollBack()
    }

    func update(_ session: StoredSession) throws {
        guard let existing = try entity(id: session.id) else {
            throw StoreError.recordNotFound(.session, id: session.id.uuidString)
        }
        existing.apply(try SessionRow(session))
        try modelContext.saveOrRollBack()
    }

    func session(id: UUID) throws -> StoredSession? {
        try entity(id: id).map { try $0.row.storedSession() }
    }

    /// The store narrows by view, environment and archive state and sorts by capture date; `SessionQuery.apply`
    /// then gives the final filter, order and limit, exactly as the in-memory repository does.
    /// A session whose payload cannot be decoded is logged and left out rather than failing the whole list.
    func sessions(matching query: SessionQuery) throws -> [StoredSession] {
        let descriptor = FetchDescriptor<SessionEntity>(
            predicate: Self.predicate(for: query),
            sortBy: [SortDescriptor(\SessionEntity.capturedAt, order: .reverse)]
        )
        var stored: [StoredSession] = []
        for entity in try modelContext.fetch(descriptor) {
            do {
                stored.append(try entity.row.storedSession())
            } catch {
                log.error("Skipped a stored session that could not be decoded")
            }
        }
        return query.apply(to: stored)
    }

    /// Reads the name columns of every row. Nothing is decoded, so a session with an unreadable payload keeps
    /// its files out of the orphan sweep.
    func referencedMediaFiles() throws -> Set<MediaFile> {
        var files: Set<MediaFile> = []
        for entity in try modelContext.fetch(FetchDescriptor<SessionEntity>()) {
            files.formUnion(entity.mediaFiles)
        }
        return files
    }

    @discardableResult
    func delete(id: UUID) throws -> Bool {
        guard let existing = try entity(id: id) else { return false }
        modelContext.delete(existing)
        try modelContext.saveOrRollBack()
        return true
    }

    func recordCounts() throws -> [RecordKind: Int] {
        [.session: try modelContext.fetchCount(FetchDescriptor<SessionEntity>())]
    }

    func deleteAll() throws {
        for entity in try modelContext.fetch(FetchDescriptor<SessionEntity>()) {
            modelContext.delete(entity)
        }
        try modelContext.saveOrRollBack()
    }

    private func entity(id: UUID) throws -> SessionEntity? {
        var descriptor = FetchDescriptor<SessionEntity>(predicate: #Predicate<SessionEntity> { $0.sessionID == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    /// Only plain comparisons of a stored column with a captured value, joined with `&&`: the forms every
    /// SwiftData version turns into SQL. `nil` fetches everything.
    static func predicate(for query: SessionQuery) -> Predicate<SessionEntity>? {
        let includeArchived = query.includeArchived
        switch (query.view?.rawValue, query.environment?.rawValue) {
        case (nil, nil):
            if includeArchived { return nil }
            return #Predicate<SessionEntity> { $0.isArchived == false }
        case (let view?, nil):
            if includeArchived { return #Predicate<SessionEntity> { $0.viewRaw == view } }
            return #Predicate<SessionEntity> { $0.viewRaw == view && $0.isArchived == false }
        case (nil, let environment?):
            if includeArchived { return #Predicate<SessionEntity> { $0.environmentRaw == environment } }
            return #Predicate<SessionEntity> { $0.environmentRaw == environment && $0.isArchived == false }
        case (let view?, let environment?):
            if includeArchived {
                return #Predicate<SessionEntity> { $0.viewRaw == view && $0.environmentRaw == environment }
            }
            return #Predicate<SessionEntity> { $0.viewRaw == view && $0.environmentRaw == environment && $0.isArchived == false }
        }
    }
}
#endif
