import Core
import Foundation

/// How much is stored: records per kind and the media files. Used for the storage screen, the export manifest
/// and to verify an erase.
public struct StoreInventory: Sendable, Equatable {
    /// Has an entry for every `RecordKind` (0 when nothing of that kind is stored).
    public var recordCounts: [RecordKind: Int]
    /// Every file in the media folder, thumbnails included.
    public var mediaFileCount: Int
    /// Bytes used by those files.
    public var mediaBytes: Int64

    /// Creates an inventory. Kinds missing from `recordCounts` are filled in as 0.
    public init(recordCounts: [RecordKind: Int], mediaFileCount: Int, mediaBytes: Int64) {
        var complete = Dictionary(uniqueKeysWithValues: RecordKind.allCases.map { ($0, 0) })
        complete.merge(recordCounts) { _, counted in counted }
        self.recordCounts = complete
        self.mediaFileCount = mediaFileCount
        self.mediaBytes = mediaBytes
    }

    /// Stored records of one kind.
    public func count(of kind: RecordKind) -> Int {
        recordCounts[kind] ?? 0
    }

    /// Stored records of every kind together. Thumbnails are files, not records, so they are not in this sum.
    public var totalRecords: Int {
        recordCounts.values.reduce(0, +)
    }

    /// True when no record of any kind and no media file is stored.
    public var isEmpty: Bool {
        totalRecords == 0 && mediaFileCount == 0 && mediaBytes == 0
    }

    /// Record kinds that still have records, in `RecordKind.allCases` order.
    public var nonEmptyKinds: [RecordKind] {
        RecordKind.allCases.filter { count(of: $0) > 0 }
    }

    /// Counts everything in every repository and the media folder.
    public static func take(repositories: RepositorySet, media: MediaStore) async throws -> StoreInventory {
        var counts: [RecordKind: Int] = [:]
        for holder in repositories.holders {
            counts.merge(try await holder.recordCounts()) { existing, counted in existing + counted }
        }
        counts.merge(try await media.recordCounts()) { existing, counted in existing + counted }
        return StoreInventory(recordCounts: counts,
                              mediaFileCount: try await media.allFiles().count,
                              mediaBytes: try await media.totalSizeBytes())
    }
}
