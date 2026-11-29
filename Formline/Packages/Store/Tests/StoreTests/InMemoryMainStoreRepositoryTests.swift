import Core
import XCTest
@testable import Store

final class InMemoryShoeRepositoryTests: XCTestCase {
    func testStoresListsAndDeletesShoes() async throws {
        try await ShoeRepositoryContract.storesListsAndDeletes(InMemoryShoeRepository())
    }

    func testCanBeSeeded() async throws {
        let repository = InMemoryShoeRepository(shoes: [Sample.shoe(1), Sample.shoe(2)])
        let all = try await repository.allShoes()
        XCTAssertEqual(all.count, 2)
    }
}

final class InMemoryProfileRepositoryTests: XCTestCase {
    func testStartsWithDefaultsAndStoresNothing() async throws {
        try await ProfileRepositoryContract.startsWithDefaults(InMemoryProfileRepository())
    }

    func testStoresProfilePreferencesAndOnboarding() async throws {
        try await ProfileRepositoryContract.storesProfilePreferencesAndOnboarding(InMemoryProfileRepository())
    }

    func testPaywallLatchHasSeenFirstResultIsOneWayAndResetOnlyByErasing() async throws {
        try await ProfileRepositoryContract.firstResultLatchIsOneWay(InMemoryProfileRepository())
    }

    func testCanBeSeeded() async throws {
        let repository = InMemoryProfileRepository(profile: RunnerProfile(heightCm: 180), hasSeenFirstResult: true)
        let profile = await repository.runnerProfile()
        XCTAssertEqual(profile.heightCm, 180)
        let seen = await repository.hasSeenFirstResult()
        XCTAssertTrue(seen)
    }

    func testOnboardingStateKeepsStepsSortedAndUnique() {
        var state = OnboardingState(completedSteps: [.profile, .welcome, .profile])
        XCTAssertEqual(state.completedSteps, [.profile, .welcome])
        state.markCompleted(.filmingGuide)
        state.markCompleted(.filmingGuide)
        XCTAssertEqual(state.completedSteps, [.filmingGuide, .profile, .welcome])
        XCTAssertTrue(state.hasCompleted(.welcome))
        XCTAssertFalse(state.hasCompleted(.healthAccess))
        XCTAssertFalse(state.isComplete)
        state.finish(at: Sample.date(5))
        XCTAssertTrue(state.isComplete)
        XCTAssertEqual(state.completedAt, Sample.date(5))
    }
}

final class InMemoryDrillProgressRepositoryTests: XCTestCase {
    func testRecordsListsAndDeletesCompletions() async throws {
        try await DrillProgressRepositoryContract.recordsListsAndDeletes(InMemoryDrillProgressRepository())
    }

    func testCanBeSeeded() async throws {
        let repository = InMemoryDrillProgressRepository(completions: [Sample.completion(1), Sample.completion(2)])
        let all = try await repository.allCompletions()
        XCTAssertEqual(all.count, 2)
    }
}
