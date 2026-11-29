import Core
import XCTest
@testable import Sync

/// The small value types the mapping is built from.
final class SyncPolicyTests: XCTestCase {
    func testOnlyAllowedIsAllowed() {
        XCTAssertTrue(SyncPolicy.allowed.isAllowed)
        XCTAssertNil(SyncPolicy.allowed.blockReason)
        for reason in SyncBlockReason.allCases {
            XCTAssertFalse(SyncPolicy.never(reason).isAllowed, reason.rawValue)
            XCTAssertEqual(SyncPolicy.never(reason).blockReason, reason)
            XCTAssertNotEqual(SyncPolicy.never(reason), .allowed)
        }
    }

    func testOnlyTheFlagReasonIsNotPermanent() {
        XCTAssertEqual(SyncBlockReason.allCases.filter { !$0.isPermanent }, [.iCloudSessionSyncOff])
        XCTAssertEqual(Set(SyncBlockReason.allCases.filter(\.isPermanent)),
                       [.healthKitDerived, .painJournal, .bodyMeasurements, .personalHealthInformation])
    }

    /// The raw values are stable tokens (they are `Codable`); pin them.
    func testBlockReasonRawValuesArePinned() {
        XCTAssertEqual(SyncBlockReason.allCases.map(\.rawValue),
                       ["healthKitDerived", "painJournal", "bodyMeasurements", "personalHealthInformation", "iCloudSessionSyncOff"])
        XCTAssertEqual(SyncBlockReason.iCloudSessionSyncOff.rawValue, FeatureFlag.iCloudSessionSync.rawValue + "Off")
    }

    /// A device-only rule gives "never" for both values of its only input.
    func testADeviceOnlyRuleIsNeverWhateverTheFlagSays() {
        for reason in SyncBlockReason.allCases {
            let rule = SyncRule.deviceOnly(reason)
            XCTAssertTrue(rule.isDeviceOnly)
            XCTAssertEqual(rule.policy(sessionSyncIsOn: true), .never(reason), reason.rawValue)
            XCTAssertEqual(rule.policy(sessionSyncIsOn: false), .never(reason), reason.rawValue)
        }
    }

    func testAFlagGatedRuleFollowsTheFlag() {
        let rule = SyncRule.whenSessionSyncIsOn
        XCTAssertFalse(rule.isDeviceOnly)
        XCTAssertEqual(rule.policy(sessionSyncIsOn: true), .allowed)
        XCTAssertEqual(rule.policy(sessionSyncIsOn: false), .never(.iCloudSessionSyncOff))
    }

    /// Every device-only rule the mapping hands out carries a permanent reason, and the flag reason is only ever
    /// produced by the flag being off.
    func testTheMappingOnlyPairsDeviceOnlyRulesWithPermanentReasons() {
        for kind in RecordKind.allCases {
            switch SyncMapping.rule(for: kind) {
            case .deviceOnly(let reason):
                XCTAssertTrue(reason.isPermanent, "\(kind)")
            case .whenSessionSyncIsOn:
                XCTAssertFalse(kind.isPersonalHealthInformation, "\(kind)")
            }
        }
    }
}
