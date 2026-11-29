import Core
import Foundation

/// A repository that could not be emptied.
public struct ErasureFailure: Sendable, Equatable {
    /// Which repository failed.
    public var area: RepositoryKind
    /// The error it gave, for the local log. Not user-facing copy.
    public var reason: String

    /// Records that `area` could not be emptied.
    public init(area: RepositoryKind, reason: String) {
        self.area = area
        self.reason = reason
    }
}

/// What "Delete everything" did, with the proof: the inventory counted again after deleting.
public struct ErasureReport: Sendable, Equatable {
    /// What was stored before. `nil` when it could not be counted.
    public var before: StoreInventory?
    /// What is still stored afterwards. `nil` when it could not be counted, which also means "not verified".
    public var remaining: StoreInventory?
    /// Every repository whose `deleteAll` threw. Empty when all of them reported success.
    public var failures: [ErasureFailure]

    /// Creates a report; `DataEraser.eraseEverything()` is what normally does.
    public init(before: StoreInventory?, remaining: StoreInventory?, failures: [ErasureFailure]) {
        self.before = before
        self.remaining = remaining
        self.failures = failures
    }

    /// True only when every repository reported success and the recount found zero records of every kind,
    /// zero media files and zero bytes.
    public var isVerifiedEmpty: Bool {
        failures.isEmpty && remaining?.isEmpty == true
    }
}

/// Deletes everything in every repository and the media folder, then counts again to verify.
public struct DataEraser: Sendable {
    private let repositories: RepositorySet
    private let media: MediaStore

    /// - Parameters:
    ///   - repositories: Every repository to empty.
    ///   - media: The media folder to delete. Nothing outside its `root` is touched.
    public init(repositories: RepositorySet, media: MediaStore) {
        self.repositories = repositories
        self.media = media
    }

    /// Never stops half-way: a repository that fails is recorded in the report and the others are still emptied.
    /// Personal health information goes first, then media, then the rest.
    public func eraseEverything() async -> ErasureReport {
        let before = try? await StoreInventory.take(repositories: repositories, media: media)

        let holders = repositories.holders
        let ordered: [any RecordHolding] = holders.filter { type(of: $0).location.holdsPersonalHealthInformation }
            + [media]
            + holders.filter { !type(of: $0).location.holdsPersonalHealthInformation }
        var failures: [ErasureFailure] = []
        for holder in ordered {
            if let failure = await Self.empty(holder) {
                failures.append(failure)
            }
        }

        let remaining = try? await StoreInventory.take(repositories: repositories, media: media)
        return ErasureReport(before: before, remaining: remaining, failures: failures)
    }

    private static func empty(_ holder: any RecordHolding) async -> ErasureFailure? {
        do {
            try await holder.deleteAll()
            return nil
        } catch {
            return ErasureFailure(area: type(of: holder).repositoryKind, reason: String(describing: error))
        }
    }
}
