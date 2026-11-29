#if canImport(SwiftData)
import Core
import Foundation
import SwiftData

/// `ProfileRepository` on the main SwiftData store: one `SettingEntity` per `ProfileSettingKey`.
@ModelActor
actor SwiftDataProfileRepository: ProfileRepository {
    func runnerProfile() throws -> RunnerProfile {
        try value(RunnerProfile.self, for: .runnerProfile) ?? RunnerProfile()
    }

    func saveRunnerProfile(_ profile: RunnerProfile) throws {
        try store(profile, for: .runnerProfile)
    }

    func displayPreferences() throws -> DisplayPreferences {
        try value(DisplayPreferences.self, for: .displayPreferences) ?? DisplayPreferences()
    }

    func saveDisplayPreferences(_ preferences: DisplayPreferences) throws {
        try store(preferences, for: .displayPreferences)
    }

    func onboardingState() throws -> OnboardingState {
        try value(OnboardingState.self, for: .onboardingState) ?? .notStarted
    }

    func saveOnboardingState(_ state: OnboardingState) throws {
        try store(state, for: .onboardingState)
    }

    func hasSeenFirstResult() throws -> Bool {
        try value(FirstResultLatch.self, for: .firstResultSeen)?.hasSeenFirstResult ?? false
    }

    func markFirstResultSeen() throws {
        try store(FirstResultLatch(hasSeenFirstResult: true), for: .firstResultSeen)
    }

    func recordCounts() throws -> [RecordKind: Int] {
        var counts: [RecordKind: Int] = [.runnerProfile: 0, .preferences: 0]
        for entity in try modelContext.fetch(FetchDescriptor<SettingEntity>()) {
            let kind = ProfileSettingKey(rawValue: entity.settingKey)?.recordKind ?? .preferences
            counts[kind, default: 0] += 1
        }
        return counts
    }

    func deleteAll() throws {
        for entity in try modelContext.fetch(FetchDescriptor<SettingEntity>()) {
            modelContext.delete(entity)
        }
        try modelContext.saveOrRollBack()
    }

    private func value<Value: Decodable>(_ type: Value.Type, for key: ProfileSettingKey) throws -> Value? {
        guard let entity = try entity(for: key) else { return nil }
        return try PayloadCoding.decode(type, from: entity.payload, kind: key.recordKind, id: key.rawValue)
    }

    private func store<Value: Encodable>(_ value: Value, for key: ProfileSettingKey) throws {
        let payload = try PayloadCoding.encode(value)
        if let existing = try entity(for: key) {
            existing.payload = payload
        } else {
            modelContext.insert(SettingEntity(settingKey: key.rawValue, payload: payload))
        }
        try modelContext.saveOrRollBack()
    }

    private func entity(for key: ProfileSettingKey) throws -> SettingEntity? {
        let rawKey = key.rawValue
        var descriptor = FetchDescriptor<SettingEntity>(predicate: #Predicate<SettingEntity> { $0.settingKey == rawKey })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }
}
#endif
