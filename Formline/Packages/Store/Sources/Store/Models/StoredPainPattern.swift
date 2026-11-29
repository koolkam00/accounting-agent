import Core
import Foundation

/// [v1.1, flag `painPatterns`] A saved observation that pain entries for one body region tend to appear together
/// with a movement measurement. It records which entries and sessions it was drawn from and nothing else: no
/// wording, no direction, no strength. Device-only, like the pain journal it comes from.
public struct StoredPainPattern: Codable, Sendable, Equatable, Identifiable {
    /// Identity of the pattern.
    public var id: UUID
    /// When the pattern was worked out.
    public var computedAt: Date
    /// Same free-text region as `PainEntry.region`.
    public var region: String
    /// Body side of those entries, when they name one.
    public var side: BodySide?
    /// The movement measurement the entries appeared together with.
    public var metric: MetricID
    /// The pain entries the pattern was drawn from.
    public var painEntryIDs: [UUID]
    /// The sessions the pattern was drawn from.
    public var sessionIDs: [UUID]

    /// Creates a pattern. `id` defaults to a new random id.
    public init(id: UUID = UUID(), computedAt: Date, region: String, side: BodySide? = nil, metric: MetricID,
                painEntryIDs: [UUID], sessionIDs: [UUID]) {
        self.id = id
        self.computedAt = computedAt
        self.region = region
        self.side = side
        self.metric = metric
        self.painEntryIDs = painEntryIDs
        self.sessionIDs = sessionIDs
    }

    /// Newest first; ties broken by id so the order is stable.
    public static func isOrderedNewestFirst(_ lhs: StoredPainPattern, _ rhs: StoredPainPattern) -> Bool {
        if lhs.computedAt != rhs.computedAt { return lhs.computedAt > rhs.computedAt }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}

extension StoredPainPattern {
    /// Keeps the last pattern for each id, so a replace never stores two patterns with the same id.
    static func deduplicated(_ patterns: [StoredPainPattern]) -> [StoredPainPattern] {
        var byID: [UUID: StoredPainPattern] = [:]
        for pattern in patterns { byID[pattern.id] = pattern }
        return Array(byID.values)
    }
}
