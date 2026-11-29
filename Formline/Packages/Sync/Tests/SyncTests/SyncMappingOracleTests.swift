import Core
import Foundation
import Sync   // deliberately not @testable: this file sees the package as the app does
import XCTest

/// Spec §1, Guideline 5.1.3(ii), checked by a second route: the mapping is compared with `SpecOracle` (a table
/// keyed by stored names) under flag snapshots the author's families do not reach: random three-state
/// snapshots, every subset of twelve flags, and snapshots decoded from stored JSON with keys that are not flags.
final class SyncMappingOracleTests: XCTestCase {
    /// Every disagreement between the mapping and the oracle under `flags`, one line each.
    private func disagreements(under flags: FeatureFlags) -> [String] {
        RecordKind.allCases.compactMap { kind in
            let policy = SyncMapping.policy(for: kind, flags: flags)
            guard let expected = SpecOracle.isAllowed(kind, under: flags) else { return "\(kind.rawValue) has no row in the oracle" }
            if policy.isAllowed != expected {
                return "\(kind.rawValue): mapping says \(policy), the spec says allowed=\(expected) under [\(SpecOracle.describe(flags))]"
            }
            if kind.isPersonalHealthInformation, policy.isAllowed || policy.blockReason?.isPermanent != true {
                return "\(kind.rawValue): personal health information got \(policy) under [\(SpecOracle.describe(flags))]"
            }
            return nil
        }
    }

    // MARK: The oracle itself

    func testTheOracleHasOneRowForEveryStoredKind() {
        XCTAssertEqual(Set(SpecOracle.mayLeaveTheDeviceWhileSessionSyncIsOn.keys), Set(RecordKind.allCases.map(\.rawValue)),
                       "a RecordKind was added, removed or renamed: decide its row in SpecOracle")
        XCTAssertEqual(FeatureFlag(rawValue: SpecOracle.gatingFlagName), SyncMapping.gatingFlag)
        XCTAssertEqual(FeatureFlag(rawValue: SpecOracle.gatingFlagName)?.defaultValue, false, "off by default")
    }

    /// The table agrees with Core's own classification: "never store personal health information in iCloud".
    func testNoRowLetsAHealthKitOrPainJournalKindLeaveTheDevice() {
        for kind in RecordKind.allCases {
            let mayLeave = SpecOracle.mayLeaveTheDeviceWhileSessionSyncIsOn[kind.rawValue]
            switch kind.origin {
            case .healthKit, .painJournal:
                XCTAssertEqual(mayLeave, false, kind.rawValue)
                XCTAssertTrue(kind.isPersonalHealthInformation, kind.rawValue)
            case .camera:
                // "Camera-derived sessions and videos sync only if flag iCloudSessionSync is on."
                XCTAssertEqual(mayLeave, true, kind.rawValue)
            case .userEntered:
                XCTAssertNotNil(mayLeave, kind.rawValue)
            }
        }
    }

    // MARK: Flag snapshots the structured families do not reach

    /// 20 000 seeded snapshots; each flag is independently unset, on or off.
    func testTheMappingAgreesWithTheSpecUnderRandomFlagSnapshots() throws {
        var generator = SeededGenerator(seed: 0x5EED_5EED_2026)
        var problems: [String] = []
        var withSyncOn = 0
        var distinct = Set<[String: Bool]>()
        for index in 0..<20_000 {
            var flags = SpecOracle.randomFlags(using: &generator)
            if index % 50 == 0 {
                // The snapshot as it would come back from storage.
                flags = try JSONDecoder().decode(FeatureFlags.self, from: JSONEncoder().encode(flags))
            }
            if flags.isEnabled(.iCloudSessionSync) { withSyncOn += 1 }
            distinct.insert(flags.overrides)
            problems += disagreements(under: flags)
        }
        XCTAssertEqual(Array(problems.prefix(5)), [], "\(problems.count) disagreements")
        // The sample is not lopsided: one third of the snapshots have the gating flag on.
        XCTAssertGreaterThan(withSyncOn, 6_000)
        XCTAssertLessThan(withSyncOn, 7_400)
        XCTAssertGreaterThan(distinct.count, 19_990, "the generator produced distinct snapshots")
    }

    /// All 4 096 on/off combinations of the twelve flags closest to sync and to health data, each over three
    /// settings of all the other flags: unset, all on, all off.
    func testTheMappingAgreesWithTheSpecUnderEverySubsetOfTheTwelveNearestFlags() {
        let nearest: [FeatureFlag] = [.iCloudSessionSync, .painJournal, .painPatterns, .watchCompanion, .treadmillDriftAnalysis,
                                      .shoeTest, .coachMode, .pdfReport, .appClip, .webCapture, .footPose, .continuedBackgroundProcessing]
        XCTAssertEqual(Set(nearest).count, 12)
        let others = FeatureFlag.allCases.filter { !nearest.contains($0) }
        XCTAssertEqual(others.count, FeatureFlag.allCases.count - 12)

        var problems: [String] = []
        var checked = 0
        for othersValue in [Bool?.none, true, false] {
            var base: [FeatureFlag: Bool] = [:]
            if let othersValue {
                for flag in others { base[flag] = othersValue }
            }
            for mask in 0..<(1 << nearest.count) {
                var overrides = base
                for (bit, flag) in nearest.enumerated() {
                    overrides[flag] = (mask >> bit) & 1 == 1
                }
                problems += disagreements(under: FeatureFlags(overrides: overrides))
                checked += 1
            }
        }
        XCTAssertEqual(checked, 3 * 4_096)
        XCTAssertEqual(Array(problems.prefix(5)), [], "\(problems.count) disagreements")
    }

    /// `FeatureFlags` is `Codable` and stores its overrides by name, so a stored snapshot can hold names that
    /// are not flags. None of them opens anything; only the exact name of the gating flag counts.
    func testNamesThatAreNotFlagsUnlockNothingInADecodedSnapshot() throws {
        func decode(_ overrides: [String: Bool]) throws -> FeatureFlags {
            try JSONDecoder().decode(FeatureFlags.self, from: JSONSerialization.data(withJSONObject: ["overrides": overrides]))
        }
        let lookalikes = ["icloudsessionsync", "ICLOUDSESSIONSYNC", " iCloudSessionSync", "iCloudSessionSync ", "iCloudSessionSyncOn",
                          "iCloudSync", "sync", "syncEverything", "*", "", "true", "allowed"]
        let recordNames = RecordKind.allCases.map(\.rawValue) + RecordKind.allCases.map { "sync." + $0.rawValue }
        var rogue: [String: Bool] = [:]
        for name in lookalikes + recordNames { rogue[name] = true }
        XCTAssertGreaterThan(rogue.count, FeatureFlag.allCases.count, "more stored names than there are flags")

        // Nothing but names that are not flags: the same as the shipping defaults.
        let onlyRogue = try decode(rogue)
        XCTAssertEqual(onlyRogue.overrides.count, rogue.count, "the names survived decoding")
        XCTAssertEqual(SyncMapping.allowedKinds(flags: onlyRogue), [])
        XCTAssertEqual(disagreements(under: onlyRogue), [])
        for kind in RecordKind.allCases {
            XCTAssertEqual(SyncMapping.policy(for: kind, flags: onlyRogue), SyncMapping.policy(for: kind, flags: .defaults), kind.rawValue)
        }

        // The same names next to the real flag, off and on.
        var withFlagOff = rogue
        withFlagOff[SpecOracle.gatingFlagName] = false
        XCTAssertEqual(SyncMapping.allowedKinds(flags: try decode(withFlagOff)), [])

        var withFlagOn = rogue
        withFlagOn[SpecOracle.gatingFlagName] = true
        let on = try decode(withFlagOn)
        XCTAssertEqual(disagreements(under: on), [])
        XCTAssertEqual(SyncMapping.allowedKinds(flags: on), SyncMapping.allowedKinds(flags: FeatureFlags(overrides: [.iCloudSessionSync: true])))
        XCTAssertEqual(SyncMapping.allowedKinds(flags: on).filter(\.isPersonalHealthInformation), [])

        // Every other real flag on by name, plus the rogue names: still nothing.
        var everythingButTheFlag = rogue
        for flag in FeatureFlag.allCases where flag.rawValue != SpecOracle.gatingFlagName { everythingButTheFlag[flag.rawValue] = true }
        XCTAssertEqual(SyncMapping.allowedKinds(flags: try decode(everythingButTheFlag)), [])
    }

    // MARK: What can ever leave

    /// With every flag on, the kinds that may leave are exactly the oracle's `true` rows, none of them has a
    /// HealthKit or pain-journal origin, and the device-only list is exactly the `false` rows.
    func testTheMostPermissiveSnapshotReleasesExactlyTheOraclesRows() {
        var everything: [FeatureFlag: Bool] = [:]
        for flag in FeatureFlag.allCases { everything[flag] = true }
        let released = SyncMapping.allowedKinds(flags: FeatureFlags(overrides: everything))

        let mayLeave = SpecOracle.mayLeaveTheDeviceWhileSessionSyncIsOn
        XCTAssertEqual(Set(released.map(\.rawValue)), Set(mayLeave.filter(\.value).keys))
        XCTAssertEqual(Set(SyncMapping.deviceOnlyKinds.map(\.rawValue)), Set(mayLeave.filter { !$0.value }.keys))
        for kind in released {
            XCTAssertTrue(kind.origin == .camera || kind.origin == .userEntered, kind.rawValue)
            XCTAssertFalse(kind.isPersonalHealthInformation, kind.rawValue)
        }
        // "Videos never leave the phone by default": the shipping snapshot releases nothing at all.
        XCTAssertEqual(SyncMapping.allowedKinds(flags: .defaults), [])
    }

    /// A rule's two possible answers, asked directly: a device-only kind has no "allowed" answer to give.
    func testNoRuleOfAPersonalHealthInformationKindHasAnAllowedAnswer() {
        for kind in RecordKind.allCases {
            let answers = [true, false].map { SyncMapping.rule(for: kind).policy(sessionSyncIsOn: $0) }
            if SpecOracle.mayLeaveTheDeviceWhileSessionSyncIsOn[kind.rawValue] == true {
                XCTAssertEqual(answers, [.allowed, .never(.iCloudSessionSyncOff)], kind.rawValue)
            } else {
                XCTAssertEqual(answers.filter(\.isAllowed), [], kind.rawValue)
                XCTAssertEqual(answers[0], answers[1], kind.rawValue)
                XCTAssertEqual(answers[0].blockReason?.isPermanent, true, kind.rawValue)
            }
        }
    }
}
