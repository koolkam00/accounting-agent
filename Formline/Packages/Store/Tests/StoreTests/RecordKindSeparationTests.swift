import Core
import XCTest
@testable import Store

/// Guideline 5.1.3(ii): personal health information is held only by the health and pain repositories, in their
/// own stores, apart from camera-derived and user-entered data.
final class RecordKindSeparationTests: XCTestCase {
    /// One concrete type per repository, as the tests and the app use them.
    private let holderTypes: [any RecordHolding.Type] = [
        InMemorySessionRepository.self, MediaStore.self, InMemoryShoeRepository.self, InMemoryProfileRepository.self,
        InMemoryDrillProgressRepository.self, InMemoryHealthCacheRepository.self, InMemoryPainJournalRepository.self,
    ]

    func testEveryRecordKindIsHeldByExactlyOneRepository() {
        for kind in RecordKind.allCases {
            let holders = RepositoryKind.allCases.filter { $0.recordKinds.contains(kind) }
            XCTAssertEqual(holders.count, 1, "\(kind) is held by \(holders)")
            XCTAssertEqual(holders.first, RepositoryKind.holder(of: kind))

            let concrete = holderTypes.filter { $0.recordKinds.contains(kind) }
            XCTAssertEqual(concrete.count, 1, "\(kind) is declared by \(concrete)")
        }
        XCTAssertEqual(RepositoryKind.allCases.flatMap(\.recordKinds).count, RecordKind.allCases.count)
        for repository in RepositoryKind.allCases {
            XCTAssertFalse(repository.recordKinds.isEmpty, "\(repository) holds nothing")
        }
    }

    func testEachRepositoryDeclaresItsRecordKinds() {
        XCTAssertEqual(holderTypes.map { $0.repositoryKind }, RepositoryKind.allCases)
        XCTAssertEqual(InMemorySessionRepository.recordKinds, [.session])
        XCTAssertEqual(MediaStore.recordKinds, [.sessionVideo, .poseTrack])
        XCTAssertEqual(InMemoryShoeRepository.recordKinds, [.shoe])
        XCTAssertEqual(InMemoryProfileRepository.recordKinds, [.runnerProfile, .preferences])
        XCTAssertEqual(InMemoryDrillProgressRepository.recordKinds, [.drillProgress])
        XCTAssertEqual(Set(InMemoryHealthCacheRepository.recordKinds), [.driftReport, .watchMetricCache, .workoutShoeTag])
        XCTAssertEqual(InMemoryPainJournalRepository.recordKinds, [.painEntry, .painPattern])
        XCTAssertEqual(FlagGatedPainJournalRepository.recordKinds, InMemoryPainJournalRepository.recordKinds)
        XCTAssertEqual(FlagGatedPainJournalRepository.location, .painStore)
    }

    func testPersonalHealthInformationIsHeldOnlyByTheHealthAndPainRepositories() {
        let healthKinds = RecordKind.allCases.filter(\.isPersonalHealthInformation)
        XCTAssertFalse(healthKinds.isEmpty)
        for kind in healthKinds {
            let holder = RepositoryKind.holder(of: kind)
            XCTAssertTrue(holder == .healthCache || holder == .painJournal, "\(kind) is held by \(holder)")
            XCTAssertTrue(holder.location.holdsPersonalHealthInformation)
        }
        for holder in holderTypes {
            let holdsHealthInformation = holder.recordKinds.contains(where: \.isPersonalHealthInformation)
            let isHealthOrPain = holder.repositoryKind == .healthCache || holder.repositoryKind == .painJournal
            XCTAssertEqual(holdsHealthInformation, isHealthOrPain, "\(holder)")
        }
    }

    func testHealthAndPainRepositoriesHoldNothingButPersonalHealthInformation() {
        for repository in [RepositoryKind.healthCache, .painJournal] {
            for kind in repository.recordKinds {
                XCTAssertTrue(kind.isPersonalHealthInformation, "\(kind) in \(repository)")
            }
        }
        XCTAssertEqual(RepositoryKind.healthCache.recordKinds.map(\.origin), Array(repeating: .healthKit, count: 3))
        XCTAssertEqual(RepositoryKind.painJournal.recordKinds.map(\.origin), [.painJournal, .painJournal])
    }

    /// Every record kind lands in a location that is allowed to hold its origin, and the three origins that need
    /// separating never share a store.
    func testEveryRecordKindIsStoredWhereItsOriginIsAllowed() {
        for kind in RecordKind.allCases {
            let location = RepositoryKind.holder(of: kind).location
            XCTAssertTrue(location.allowedOrigins.contains(kind.origin), "\(kind) (\(kind.origin)) must not be stored in \(location)")
            XCTAssertEqual(location.holdsPersonalHealthInformation, kind.isPersonalHealthInformation, "\(kind) in \(location)")
        }
        XCTAssertEqual(RepositoryKind.healthCache.location, .healthStore)
        XCTAssertEqual(RepositoryKind.painJournal.location, .painStore)
        XCTAssertEqual(RepositoryKind.media.location, .mediaFiles)
        for repository in [RepositoryKind.sessions, .shoes, .profile, .drillProgress] {
            XCTAssertEqual(repository.location, .mainStore)
        }
        XCTAssertTrue(StorageLocation.mainStore.allowedOrigins.isDisjoint(with: [.healthKit, .painJournal]))
        XCTAssertTrue(StorageLocation.mediaFiles.allowedOrigins.isDisjoint(with: [.healthKit, .painJournal]))
        XCTAssertTrue(StorageLocation.healthStore.allowedOrigins.isDisjoint(with: StorageLocation.painStore.allowedOrigins))
        XCTAssertEqual(StorageLocation.allCases.filter(\.holdsPersonalHealthInformation), [.healthStore, .painStore])
    }

    func testRepositorySetAndMediaTogetherCoverEveryRecordKindOnce() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let repositories = RepositorySet.inMemory()
        let media = MediaStore(root: temp.url.appendingPathComponent("Media", isDirectory: true))
        let holders: [any RecordHolding] = repositories.holders + [media]

        XCTAssertEqual(Set(holders.map { type(of: $0).repositoryKind }), Set(RepositoryKind.allCases))
        XCTAssertEqual(holders.count, RepositoryKind.allCases.count)
        var seen: [RecordKind] = []
        for holder in holders {
            let counted = try await holder.recordCounts()
            XCTAssertEqual(Set(counted.keys), Set(type(of: holder).recordKinds), "\(type(of: holder)) must count exactly its own kinds")
            seen += counted.keys
        }
        XCTAssertEqual(seen.count, RecordKind.allCases.count)
        XCTAssertEqual(Set(seen), Set(RecordKind.allCases))
        XCTAssertEqual(type(of: repositories.holders[0]).repositoryKind, .painJournal, "personal health information is erased first")
        XCTAssertEqual(type(of: repositories.holders[1]).repositoryKind, .healthCache)
    }

    /// Flag `painJournal` is v1.1 and off by default; no other repository is flagged.
    func testOnlyThePainJournalIsBehindAFeatureFlag() {
        XCTAssertEqual(RepositoryKind.painJournal.featureFlag, .painJournal)
        XCTAssertEqual(RepositoryKind.allCases.filter { $0.featureFlag != nil }, [.painJournal])
        XCTAssertFalse(FeatureFlags.defaults.isEnabled(.painJournal))
        XCTAssertFalse(FeatureFlags.defaults.isEnabled(.painPatterns))
    }
}
