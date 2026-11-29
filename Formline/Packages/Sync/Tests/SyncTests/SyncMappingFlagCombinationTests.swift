import Core
import XCTest
@testable import Sync

/// The unit test the spec demands on the sync mapping (§1, Guideline 5.1.3(ii)), run over flag combinations:
/// each single flag on, all flags on, all off, and several more families.
final class SyncMappingFlagCombinationTests: XCTestCase {
    // MARK: The combinations themselves are what they claim to be

    func testTheFlagCasesAreNotEmptyHanded() {
        let flagCount = FeatureFlag.allCases.count
        XCTAssertGreaterThanOrEqual(flagCount, 27)

        XCTAssertEqual(FlagCases.eachSingleFlagOn.count, flagCount)
        for (flag, flagCase) in zip(FeatureFlag.allCases, FlagCases.eachSingleFlagOn) {
            XCTAssertEqual(FeatureFlag.allCases.filter { flagCase.flags.isEnabled($0) }, [flag], flagCase.name)
        }
        XCTAssertEqual(FeatureFlag.allCases.filter { FlagCases.allOff.flags.isEnabled($0) }, [])
        XCTAssertEqual(FeatureFlag.allCases.filter { FlagCases.allOn.flags.isEnabled($0) }, FeatureFlag.allCases)
        XCTAssertEqual(FlagCases.required.count, flagCount + 2)

        XCTAssertEqual(FlagCases.eachSingleFlagOnOverDefaults.count, flagCount)
        for (flag, flagCase) in zip(FeatureFlag.allCases, FlagCases.eachSingleFlagOnOverDefaults) {
            XCTAssertTrue(flagCase.flags.isEnabled(flag), flagCase.name)
        }
        XCTAssertEqual(FlagCases.allButOneFlagOn.count, flagCount)
        for (flag, flagCase) in zip(FeatureFlag.allCases, FlagCases.allButOneFlagOn) {
            XCTAssertEqual(FeatureFlag.allCases.filter { !flagCase.flags.isEnabled($0) }, [flag], flagCase.name)
        }
        XCTAssertEqual(FlagCases.everyPairOfFlagsOn.count, flagCount * (flagCount - 1) / 2)
        for flagCase in FlagCases.everyPairOfFlagsOn {
            XCTAssertEqual(FeatureFlag.allCases.filter { flagCase.flags.isEnabled($0) }.count, 2, flagCase.name)
        }
        XCTAssertEqual(FlagCases.all.count, 3 * flagCount + 3 + flagCount * (flagCount - 1) / 2)

        // Both values of the gating flag are well represented.
        XCTAssertGreaterThan(FlagCases.all.filter { $0.flags.isEnabled(.iCloudSessionSync) }.count, flagCount)
        XCTAssertGreaterThan(FlagCases.all.filter { !$0.flags.isEnabled(.iCloudSessionSync) }.count, flagCount)
    }

    // MARK: Personal health information never syncs

    /// For EVERY combination of {each single flag on, all flags on, all off}, personal-health-information kinds
    /// are never allowed.
    func testPersonalHealthInformationIsNeverAllowedWithEachSingleFlagOnAllOnOrAllOff() {
        let healthInformation = RecordKind.allCases.filter(\.isPersonalHealthInformation)
        // Drift reports, the Watch metric cache, workout shoe tags, pain entries, pain patterns.
        XCTAssertGreaterThanOrEqual(healthInformation.count, 5)
        var checked = 0
        for flagCase in FlagCases.required {
            for kind in healthInformation {
                let policy = SyncMapping.policy(for: kind, flags: flagCase.flags)
                XCTAssertFalse(policy.isAllowed, "\(kind) under \(flagCase.name)")
                XCTAssertEqual(policy.blockReason?.isPermanent, true, "\(kind) under \(flagCase.name)")
                checked += 1
            }
        }
        XCTAssertEqual(checked, (FeatureFlag.allCases.count + 2) * healthInformation.count)
    }

    func testPersonalHealthInformationIsNeverAllowedUnderAnyOtherCombinationEither() {
        for flagCase in FlagCases.all {
            for kind in RecordKind.allCases where kind.isPersonalHealthInformation {
                XCTAssertFalse(SyncMapping.policy(for: kind, flags: flagCase.flags).isAllowed, "\(kind) under \(flagCase.name)")
            }
        }
    }

    /// Device-only kinds (personal health information and the runner profile) give the same answer, with the
    /// same permanent reason, whatever the flags.
    func testDeviceOnlyKindsGiveTheSameAnswerUnderEveryCombination() {
        for kind in ExpectedKinds.deviceOnly {
            let reference = SyncMapping.policy(for: kind, flags: .defaults)
            XCTAssertFalse(reference.isAllowed, "\(kind)")
            XCTAssertEqual(reference.blockReason?.isPermanent, true, "\(kind)")
            for flagCase in FlagCases.all {
                XCTAssertEqual(SyncMapping.policy(for: kind, flags: flagCase.flags), reference, "\(kind) under \(flagCase.name)")
            }
        }
    }

    // MARK: Camera kinds flip only with iCloudSessionSync

    /// Camera kinds flip only with `iCloudSessionSync`: no other single flag lets them out.
    func testCameraKindsAreAllowedByNoSingleFlagExceptICloudSessionSync() {
        for flagCase in FlagCases.eachSingleFlagOn + FlagCases.eachSingleFlagOnOverDefaults {
            let syncIsOn = flagCase.flags.isEnabled(.iCloudSessionSync)
            for kind in ExpectedKinds.camera {
                let expected: SyncPolicy = syncIsOn ? .allowed : .never(.iCloudSessionSyncOff)
                XCTAssertEqual(SyncMapping.policy(for: kind, flags: flagCase.flags), expected, "\(kind) under \(flagCase.name)")
            }
        }
        // Exactly one of the single-flag cases lets a session out, and it is the gating flag's.
        let letsSessionsOut = FlagCases.eachSingleFlagOn.filter { SyncMapping.policy(for: .session, flags: $0.flags).isAllowed }
        XCTAssertEqual(letsSessionsOut.map(\.name), ["only iCloudSessionSync on"])
    }

    func testCameraKindsFollowTheGatingFlagUnderEveryCombination() {
        for flagCase in FlagCases.all {
            let expected: SyncPolicy = flagCase.flags.isEnabled(.iCloudSessionSync) ? .allowed : .never(.iCloudSessionSyncOff)
            for kind in ExpectedKinds.camera + ExpectedKinds.otherFlagGated {
                XCTAssertEqual(SyncMapping.policy(for: kind, flags: flagCase.flags), expected, "\(kind) under \(flagCase.name)")
            }
        }
    }

    func testEveryOtherFlagOnTogetherStillLetsNothingOutWhileTheGatingFlagIsOff() {
        let allButSync = FlagCases.explicit(on: Set(FeatureFlag.allCases).subtracting([.iCloudSessionSync]))
        XCTAssertEqual(SyncMapping.allowedKinds(flags: allButSync), [])
        for kind in ExpectedKinds.camera {
            XCTAssertEqual(SyncMapping.policy(for: kind, flags: allButSync), .never(.iCloudSessionSyncOff), "\(kind)")
        }
        // And with everything on, exactly the flag-gated kinds are let out.
        XCTAssertEqual(Set(SyncMapping.allowedKinds(flags: FlagCases.allOn.flags)), Set(ExpectedKinds.flagGated))
    }

    /// Flipping only the gating flag, on top of any combination, flips every flag-gated kind and nothing else.
    func testFlippingOnlyTheGatingFlagFlipsExactlyTheFlagGatedKinds() {
        for flagCase in FlagCases.all {
            let on = flagCase.flags.setting(.iCloudSessionSync, to: true)
            let off = flagCase.flags.setting(.iCloudSessionSync, to: false)
            let flipped = RecordKind.allCases.filter { SyncMapping.policy(for: $0, flags: on) != SyncMapping.policy(for: $0, flags: off) }
            XCTAssertEqual(Set(flipped), Set(ExpectedKinds.flagGated), flagCase.name)
        }
    }

    // MARK: Only one flag is read

    /// The mapping's answer under any combination equals its answer under a snapshot that keeps only the gating
    /// flag. Together with `SyncRule` taking a single Boolean, this is why the families above are enough.
    func testTheAnswerDependsOnTheGatingFlagAlone() {
        for flagCase in FlagCases.all {
            let reduced = FeatureFlags(overrides: [.iCloudSessionSync: flagCase.flags.isEnabled(.iCloudSessionSync)])
            for kind in RecordKind.allCases {
                XCTAssertEqual(SyncMapping.policy(for: kind, flags: flagCase.flags), SyncMapping.policy(for: kind, flags: reduced),
                               "\(kind) under \(flagCase.name)")
                XCTAssertEqual(SyncMapping.policy(for: kind, flags: flagCase.flags),
                               SyncMapping.rule(for: kind).policy(sessionSyncIsOn: flagCase.flags.isEnabled(.iCloudSessionSync)),
                               "\(kind) under \(flagCase.name)")
            }
        }
    }

    /// Changing any flag other than the gating one, on top of any combination, changes no answer.
    func testTogglingAnyOtherFlagChangesNothing() {
        let bases = [FlagCases.allOff, FlagCases.allOn, FlagCases.defaults,
                     FlagCase(name: "only sync on", flags: FlagCases.explicit(on: [.iCloudSessionSync]))]
        for base in bases {
            for flag in FeatureFlag.allCases where flag != .iCloudSessionSync {
                let toggled = base.flags.setting(flag, to: !base.flags.isEnabled(flag))
                for kind in RecordKind.allCases {
                    XCTAssertEqual(SyncMapping.policy(for: kind, flags: toggled), SyncMapping.policy(for: kind, flags: base.flags),
                                   "\(kind): toggling \(flag.rawValue) over \(base.name)")
                }
            }
        }
    }
}
