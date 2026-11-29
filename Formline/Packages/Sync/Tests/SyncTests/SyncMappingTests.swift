import Core
import XCTest
@testable import Sync

/// Spec §1, Guideline 5.1.3(ii): "never store personal health information in iCloud ... Enforce all of this
/// with a unit test on the sync mapping." This file checks the rule for each kind of record; the flag
/// combinations are in `SyncMappingFlagCombinationTests`.
final class SyncMappingTests: XCTestCase {
    private let syncOn = FeatureFlags(overrides: [.iCloudSessionSync: true])
    private let syncOff = FeatureFlags(overrides: [.iCloudSessionSync: false])

    // MARK: Every RecordKind case is covered

    func testTheHandWrittenExpectationsNameEveryRecordKindExactlyOnce() {
        XCTAssertEqual(ExpectedKinds.everything.count, RecordKind.allCases.count)
        XCTAssertEqual(Set(ExpectedKinds.everything), Set(RecordKind.allCases), "a RecordKind was added: decide its sync rule and add it to ExpectedKinds")
        XCTAssertEqual(Set(ExpectedKinds.everything).count, ExpectedKinds.everything.count, "a kind is listed twice")
    }

    func testEveryRecordKindHasExactlyTheRuleTheSpecGivesIt() {
        var expected: [RecordKind: SyncRule] = [:]
        for kind in ExpectedKinds.healthKitDerived { expected[kind] = .deviceOnly(.healthKitDerived) }
        for kind in ExpectedKinds.painJournal { expected[kind] = .deviceOnly(.painJournal) }
        for kind in ExpectedKinds.bodyMeasurements { expected[kind] = .deviceOnly(.bodyMeasurements) }
        for kind in ExpectedKinds.flagGated { expected[kind] = .whenSessionSyncIsOn }

        for kind in RecordKind.allCases {
            XCTAssertEqual(SyncMapping.rule(for: kind), expected[kind], "\(kind)")
        }
        XCTAssertEqual(expected.count, RecordKind.allCases.count)
    }

    func testEveryRecordKindGetsADecisionUnderBothValuesOfTheFlag() {
        for kind in RecordKind.allCases {
            let on = SyncMapping.policy(for: kind, flags: syncOn)
            let off = SyncMapping.policy(for: kind, flags: syncOff)
            XCTAssertFalse(off.isAllowed, "\(kind) with the flag off")
            XCTAssertNotNil(off.blockReason, "\(kind) with the flag off has no reason")
            if on.isAllowed {
                XCTAssertEqual(off, .never(.iCloudSessionSyncOff), "\(kind)")
            } else {
                XCTAssertEqual(on, off, "\(kind) is device-only, so the flag must not change anything")
                XCTAssertEqual(on.blockReason?.isPermanent, true, "\(kind)")
            }
        }
    }

    // MARK: The individual rules

    /// "HealthKit-derived data (Drift results, Watch metrics) is never synced. It is re-derived per device."
    func testHealthKitDerivedKindsAreDeviceOnly() {
        for kind in ExpectedKinds.healthKitDerived {
            XCTAssertEqual(kind.origin, .healthKit, "\(kind)")
            XCTAssertEqual(SyncMapping.policy(for: kind, flags: syncOn), .never(.healthKitDerived), "\(kind)")
            XCTAssertEqual(SyncMapping.policy(for: kind, flags: syncOff), .never(.healthKitDerived), "\(kind)")
            XCTAssertEqual(SyncMapping.policy(for: kind, flags: .defaults), .never(.healthKitDerived), "\(kind)")
        }
    }

    /// "The pain/injury journal is device-only."
    func testPainJournalKindsAreDeviceOnlyEvenWithThePainFlagsOn() {
        let everythingPainRelatedOn = FeatureFlags(overrides: [.painJournal: true, .painPatterns: true, .iCloudSessionSync: true])
        for kind in ExpectedKinds.painJournal {
            XCTAssertEqual(kind.origin, .painJournal, "\(kind)")
            XCTAssertEqual(SyncMapping.policy(for: kind, flags: everythingPainRelatedOn), .never(.painJournal), "\(kind)")
            XCTAssertEqual(SyncMapping.policy(for: kind, flags: syncOn), .never(.painJournal), "\(kind)")
            XCTAssertEqual(SyncMapping.policy(for: kind, flags: .defaults), .never(.painJournal), "\(kind)")
        }
    }

    /// The runner profile holds height and leg length: body measurements stay on the device.
    /// This does not lean on Core calling the profile personal health information: the mapping says so itself.
    func testRunnerProfileIsDeviceOnlyUnderEveryFlagCombination() {
        XCTAssertEqual(SyncMapping.rule(for: .runnerProfile), .deviceOnly(.bodyMeasurements))
        XCTAssertEqual(SyncMapping.policy(for: .runnerProfile, flags: syncOn), .never(.bodyMeasurements))
        XCTAssertEqual(SyncMapping.policy(for: .runnerProfile, flags: .defaults), .never(.bodyMeasurements))
        for flagCase in FlagCases.all {
            XCTAssertEqual(SyncMapping.policy(for: .runnerProfile, flags: flagCase.flags), .never(.bodyMeasurements), flagCase.name)
        }
    }

    /// "Camera-derived sessions and videos sync only if flag iCloudSessionSync is on."
    func testCameraKindsAreAllowedWithTheFlagOnAndBlockedWithItOff() {
        for kind in ExpectedKinds.camera {
            XCTAssertEqual(kind.origin, .camera, "\(kind)")
            XCTAssertEqual(SyncMapping.policy(for: kind, flags: syncOn), .allowed, "\(kind)")
            XCTAssertEqual(SyncMapping.policy(for: kind, flags: syncOff), .never(.iCloudSessionSyncOff), "\(kind)")
        }
        XCTAssertEqual(Set(RecordKind.allCases.filter { $0.origin == .camera }), Set(ExpectedKinds.camera), "every camera-derived kind is in the list")
    }

    func testShoesPreferencesAndDrillProgressAreAllowedOnlyWithTheFlagOn() {
        for kind in ExpectedKinds.otherFlagGated {
            XCTAssertEqual(kind.origin, .userEntered, "\(kind)")
            XCTAssertEqual(SyncMapping.policy(for: kind, flags: syncOn), .allowed, "\(kind)")
            XCTAssertEqual(SyncMapping.policy(for: kind, flags: syncOff), .never(.iCloudSessionSyncOff), "\(kind)")
        }
    }

    // MARK: Personal health information

    /// `RecordKind.isPersonalHealthInformation` implies never.
    func testEveryKindCoreCallsPersonalHealthInformationHasADeviceOnlyRule() {
        let healthInformation = RecordKind.allCases.filter(\.isPersonalHealthInformation)
        // Core may classify more kinds this way later (the loop below then covers them), but never fewer.
        XCTAssertTrue(Set(healthInformation).isSuperset(of: ExpectedKinds.healthKitDerived + ExpectedKinds.painJournal),
                      "Core no longer calls a HealthKit or pain-journal kind personal health information")
        for kind in healthInformation {
            XCTAssertTrue(SyncMapping.rule(for: kind).isDeviceOnly, "\(kind)")
            // A device-only rule has one input, and neither of its values lets the record out.
            XCTAssertFalse(SyncMapping.rule(for: kind).policy(sessionSyncIsOn: true).isAllowed, "\(kind)")
            XCTAssertFalse(SyncMapping.rule(for: kind).policy(sessionSyncIsOn: false).isAllowed, "\(kind)")
        }
    }

    func testEveryKindWithAHealthOrPainOriginIsDeviceOnly() {
        for kind in RecordKind.allCases where kind.origin == .healthKit || kind.origin == .painJournal {
            XCTAssertTrue(kind.isPersonalHealthInformation, "\(kind)")
            XCTAssertTrue(SyncMapping.deviceOnlyKinds.contains(kind), "\(kind)")
        }
    }

    /// The safety net: a kind listed as flag-gated is still device-only if Core calls it personal health information.
    func testCoresClassificationOverridesAFlagGatedListing() {
        XCTAssertEqual(SyncMapping.flagGatedRule(isPersonalHealthInformation: true), .deviceOnly(.personalHealthInformation))
        XCTAssertEqual(SyncMapping.flagGatedRule(isPersonalHealthInformation: false), .whenSessionSyncIsOn)
        XCTAssertTrue(SyncBlockReason.personalHealthInformation.isPermanent)
        let rule = SyncMapping.flagGatedRule(isPersonalHealthInformation: true)
        XCTAssertEqual(rule.policy(sessionSyncIsOn: true), .never(.personalHealthInformation))
        XCTAssertEqual(rule.policy(sessionSyncIsOn: false), .never(.personalHealthInformation))
    }

    // MARK: Defaults and helpers

    /// "It is off by default and reserved for v1.1 pending a legal check."
    func testTheGatingFlagIsICloudSessionSyncAndItIsOffByDefault() {
        XCTAssertEqual(SyncMapping.gatingFlag, .iCloudSessionSync)
        XCTAssertFalse(FeatureFlag.iCloudSessionSync.defaultValue)
        XCTAssertFalse(FeatureFlags.defaults.isEnabled(.iCloudSessionSync))
        XCTAssertFalse(FeatureFlags().isEnabled(.iCloudSessionSync))
        XCTAssertEqual(FeatureFlag.iCloudSessionSync.release, .v1_1)
    }

    /// With defaults nothing at all is allowed.
    func testWithDefaultFlagsNothingAtAllIsAllowed() {
        for flags in [FeatureFlags.defaults, FeatureFlags(), FeatureFlags(overrides: [:])] {
            for kind in RecordKind.allCases {
                XCTAssertFalse(SyncMapping.policy(for: kind, flags: flags).isAllowed, "\(kind)")
            }
            XCTAssertEqual(SyncMapping.allowedKinds(flags: flags), [])
        }
    }

    func testAllowedKindsAndDeviceOnlyKindsSplitTheRecordKindsBetweenThem() {
        XCTAssertEqual(Set(SyncMapping.deviceOnlyKinds), Set(ExpectedKinds.deviceOnly))
        XCTAssertEqual(Set(SyncMapping.allowedKinds(flags: syncOn)), Set(ExpectedKinds.flagGated))
        XCTAssertEqual(SyncMapping.allowedKinds(flags: syncOff), [])
        XCTAssertEqual(Set(SyncMapping.deviceOnlyKinds).union(SyncMapping.allowedKinds(flags: syncOn)), Set(RecordKind.allCases))
        XCTAssertTrue(Set(SyncMapping.deviceOnlyKinds).isDisjoint(with: SyncMapping.allowedKinds(flags: FlagCases.allOn.flags)))
        // Both lists keep RecordKind.allCases order.
        XCTAssertEqual(SyncMapping.deviceOnlyKinds, RecordKind.allCases.filter { ExpectedKinds.deviceOnly.contains($0) })
        XCTAssertEqual(SyncMapping.allowedKinds(flags: syncOn), RecordKind.allCases.filter { ExpectedKinds.flagGated.contains($0) })
    }
}
