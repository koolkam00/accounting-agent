import Core
import Foundation
import XCTest
@testable import Store

/// Behaviour every `ShoeRepository` must show. Expects an EMPTY repository.
enum ShoeRepositoryContract {
    static func storesListsAndDeletes(_ repository: any ShoeRepository, file: StaticString = #filePath, line: UInt = #line) async throws {
        let old = Sample.shoe(1, addedAt: Sample.date(0))
        let retired = Sample.shoe(2, addedAt: Sample.date(100), retiredAt: Sample.date(500))
        let new = Sample.shoe(3, addedAt: Sample.date(200), nickname: "Race day")
        for shoe in [old, retired, new] {
            try await repository.save(shoe)
        }

        let all = try await repository.allShoes()
        XCTAssertEqual(all, [new, retired, old], "most recently added first", file: file, line: line)
        let active = try await repository.shoes(includingRetired: false)
        XCTAssertEqual(active, [new, old], "retired shoes are left out unless asked for", file: file, line: line)

        var renamed = old
        renamed.nickname = "Daily"
        renamed.retiredAt = Sample.date(900)
        try await repository.save(renamed)
        let stored = try await repository.shoe(id: old.id)
        XCTAssertEqual(stored, renamed, "save replaces the shoe with the same id", file: file, line: line)
        let activeAfterRetiring = try await repository.shoes(includingRetired: false)
        XCTAssertEqual(activeAfterRetiring, [new], file: file, line: line)
        let counts = try await repository.recordCounts()
        XCTAssertEqual(counts, [.shoe: 3], file: file, line: line)

        let removed = try await repository.delete(id: new.id)
        XCTAssertTrue(removed, file: file, line: line)
        let removedAgain = try await repository.delete(id: new.id)
        XCTAssertFalse(removedAgain, file: file, line: line)
        let missing = try await repository.shoe(id: new.id)
        XCTAssertNil(missing, file: file, line: line)

        try await repository.deleteAll()
        let afterDeleteAll = try await repository.recordCounts()
        XCTAssertEqual(afterDeleteAll, [.shoe: 0], file: file, line: line)
    }
}

/// Behaviour every `ProfileRepository` must show. Expects an EMPTY repository.
enum ProfileRepositoryContract {
    static func startsWithDefaults(_ repository: any ProfileRepository, file: StaticString = #filePath, line: UInt = #line) async throws {
        let profile = try await repository.runnerProfile()
        XCTAssertEqual(profile, RunnerProfile(), file: file, line: line)
        let preferences = try await repository.displayPreferences()
        XCTAssertEqual(preferences, DisplayPreferences(), file: file, line: line)
        let onboarding = try await repository.onboardingState()
        XCTAssertEqual(onboarding, .notStarted, file: file, line: line)
        let counts = try await repository.recordCounts()
        XCTAssertEqual(counts, [.runnerProfile: 0, .preferences: 0], "reading defaults stores nothing", file: file, line: line)
    }

    static func storesProfilePreferencesAndOnboarding(_ repository: any ProfileRepository, file: StaticString = #filePath, line: UInt = #line) async throws {
        let profile = RunnerProfile(heightCm: 168, legLengthCmOverride: 91, displayName: "Maya")
        try await repository.saveRunnerProfile(profile)
        let preferences = DisplayPreferences(units: .imperial, angleConvention: .included, prefersDetailedResults: true)
        try await repository.saveDisplayPreferences(preferences)
        var onboarding = OnboardingState()
        onboarding.markCompleted(.welcome)
        onboarding.markCompleted(.profile)
        onboarding.finish(at: Sample.date(60))
        try await repository.saveOnboardingState(onboarding)

        let storedProfile = try await repository.runnerProfile()
        XCTAssertEqual(storedProfile, profile, file: file, line: line)
        let storedPreferences = try await repository.displayPreferences()
        XCTAssertEqual(storedPreferences, preferences, file: file, line: line)
        let storedOnboarding = try await repository.onboardingState()
        XCTAssertEqual(storedOnboarding, onboarding, file: file, line: line)
        let counts = try await repository.recordCounts()
        XCTAssertEqual(counts, [.runnerProfile: 1, .preferences: 2], file: file, line: line)

        try await repository.saveRunnerProfile(RunnerProfile(heightCm: 170))
        let replaced = try await repository.runnerProfile()
        XCTAssertEqual(replaced, RunnerProfile(heightCm: 170), file: file, line: line)
        let countsAfterReplacing = try await repository.recordCounts()
        XCTAssertEqual(countsAfterReplacing[.runnerProfile], 1, file: file, line: line)
    }

    /// Rule: "The paywall never appears before the first result." The latch starts false, is one-way, and only
    /// erasing everything resets it.
    static func firstResultLatchIsOneWay(_ repository: any ProfileRepository, file: StaticString = #filePath, line: UInt = #line) async throws {
        let before = try await repository.hasSeenFirstResult()
        XCTAssertFalse(before, "no result seen yet, so the paywall may not appear", file: file, line: line)
        let beforeFailingClosed = await repository.hasSeenFirstResultFailingClosed()
        XCTAssertFalse(beforeFailingClosed, file: file, line: line)

        try await repository.markFirstResultSeen()
        try await repository.markFirstResultSeen()
        let after = try await repository.hasSeenFirstResult()
        XCTAssertTrue(after, file: file, line: line)
        let afterFailingClosed = await repository.hasSeenFirstResultFailingClosed()
        XCTAssertTrue(afterFailingClosed, file: file, line: line)
        let counts = try await repository.recordCounts()
        XCTAssertEqual(counts, [.runnerProfile: 0, .preferences: 1], file: file, line: line)

        try await repository.saveDisplayPreferences(DisplayPreferences(units: .imperial))
        let stillSeen = try await repository.hasSeenFirstResult()
        XCTAssertTrue(stillSeen, "saving something else must not reset the latch", file: file, line: line)

        try await repository.deleteAll()
        let afterErase = try await repository.hasSeenFirstResult()
        XCTAssertFalse(afterErase, "after erasing, the paywall waits for a first result again", file: file, line: line)
        let emptied = try await repository.recordCounts()
        XCTAssertEqual(emptied, [.runnerProfile: 0, .preferences: 0], file: file, line: line)
        let preferences = try await repository.displayPreferences()
        XCTAssertEqual(preferences, DisplayPreferences(), file: file, line: line)
    }
}

/// Behaviour every `DrillProgressRepository` must show. Expects an EMPTY repository.
enum DrillProgressRepositoryContract {
    static func recordsListsAndDeletes(_ repository: any DrillProgressRepository, file: StaticString = #filePath, line: UInt = #line) async throws {
        let first = Sample.completion(1, drillID: "a-skip", completedAt: Sample.date(0), sessionID: Sample.uuid(1))
        let second = Sample.completion(2, drillID: "wall-drive", completedAt: Sample.date(100))
        let third = Sample.completion(3, drillID: "a-skip", completedAt: Sample.date(200))
        for completion in [first, second, third] {
            try await repository.record(completion)
        }

        let all = try await repository.allCompletions()
        XCTAssertEqual(all, [third, second, first], "newest first", file: file, line: line)
        let skips = try await repository.completions(forDrill: "a-skip")
        XCTAssertEqual(skips, [third, first], file: file, line: line)
        let unknown = try await repository.completions(forDrill: "unknown")
        XCTAssertEqual(unknown, [], file: file, line: line)

        let progress = try await repository.progress()
        XCTAssertEqual(progress, [
            DrillProgress(drillID: "a-skip", completionCount: 2, lastCompletedAt: Sample.date(200)),
            DrillProgress(drillID: "wall-drive", completionCount: 1, lastCompletedAt: Sample.date(100)),
        ], file: file, line: line)

        var moved = first
        moved.completedAt = Sample.date(300)
        try await repository.record(moved)
        let afterReplacing = try await repository.allCompletions()
        XCTAssertEqual(afterReplacing, [moved, third, second], "record replaces the completion with the same id", file: file, line: line)
        let counts = try await repository.recordCounts()
        XCTAssertEqual(counts, [.drillProgress: 3], file: file, line: line)

        let removed = try await repository.delete(id: second.id)
        XCTAssertTrue(removed, file: file, line: line)
        let removedAgain = try await repository.delete(id: second.id)
        XCTAssertFalse(removedAgain, file: file, line: line)

        try await repository.deleteAll()
        let afterDeleteAll = try await repository.recordCounts()
        XCTAssertEqual(afterDeleteAll, [.drillProgress: 0], file: file, line: line)
    }
}
