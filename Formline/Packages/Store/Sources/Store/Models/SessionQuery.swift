import Core
import Foundation

/// Which stored sessions to list. Results are always newest first.
public struct SessionQuery: Sendable, Equatable {
    /// Only sessions filmed from this view; `nil` = any.
    public var view: CameraView?
    /// Only sessions filmed in this environment; `nil` = any.
    public var environment: CaptureEnvironment?
    /// Only sessions filmed in this shoe; `nil` = any.
    public var shoeID: UUID?
    /// Archived sessions are left out unless asked for.
    public var includeArchived: Bool
    /// Keep at most this many (the newest); `nil` = all.
    public var limit: Int?

    /// Creates a query. With no arguments it matches every session that is not archived.
    public init(view: CameraView? = nil, environment: CaptureEnvironment? = nil, shoeID: UUID? = nil,
                includeArchived: Bool = false, limit: Int? = nil) {
        self.view = view
        self.environment = environment
        self.shoeID = shoeID
        self.includeArchived = includeArchived
        self.limit = limit
    }

    /// What the history screen shows: every session that is not archived.
    public static let history = SessionQuery()
    /// Every stored session, archived ones included (export, erase, orphan checks).
    public static let everything = SessionQuery(includeArchived: true)

    /// True when the session passes every filter of the query (the limit is not a filter).
    public func matches(_ session: StoredSession) -> Bool {
        if let view, session.view != view { return false }
        if let environment, session.environment != environment { return false }
        if let shoeID, session.shoeID != shoeID { return false }
        if !includeArchived, session.isArchived { return false }
        return true
    }

    /// Filters, orders newest first and applies the limit. Every repository implementation returns exactly this,
    /// so the in-memory and SwiftData stores cannot drift apart.
    public func apply(to sessions: [StoredSession]) -> [StoredSession] {
        let ordered = sessions.filter(matches).sorted(by: StoredSession.isOrderedNewestFirst)
        guard let limit else { return ordered }
        return Array(ordered.prefix(max(0, limit)))
    }
}
