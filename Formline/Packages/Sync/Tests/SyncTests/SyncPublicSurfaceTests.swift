import Core
import Foundation
import Sync   // deliberately not @testable
import XCTest

/// The package as the app and the repo-wide policy tests see it.
///
/// Every other test file in this target may use `@testable import`, which hides a declaration that lost its
/// `public`. This file does not, so it stops compiling if anything the contract names (B5: `SyncPolicy`,
/// `SyncMapping.policy(for: RecordKind, flags:)`) or the composition root needs is no longer public.
final class SyncPublicSurfaceTests: XCTestCase {
    private func requireSendable<Value: Sendable>(_: Value.Type) {}
    private func requireHashable<Value: Hashable>(_: Value.Type) {}
    private func requireCodable<Value: Codable>(_: Value.Type) {}

    /// Contract B5: `SyncMapping.policy(for: RecordKind, flags:)` returning a `SyncPolicy`.
    func testTheContractEntryPointIsUsableFromOutsideThePackage() {
        let policy: SyncPolicy = SyncMapping.policy(for: .session, flags: .defaults)
        XCTAssertEqual(policy, .never(.iCloudSessionSyncOff))
        XCTAssertFalse(policy.isAllowed)
        XCTAssertEqual(policy.blockReason, .iCloudSessionSyncOff)

        let whenOn: SyncPolicy = SyncMapping.policy(for: .session, flags: FeatureFlags(overrides: [SyncMapping.gatingFlag: true]))
        XCTAssertEqual(whenOn, .allowed)
        XCTAssertNil(whenOn.blockReason)

        let rule: SyncRule = SyncMapping.rule(for: .painEntry)
        XCTAssertEqual(rule, .deviceOnly(.painJournal))
        XCTAssertTrue(rule.isDeviceOnly)
        XCTAssertEqual(rule.policy(sessionSyncIsOn: true), .never(.painJournal))
        XCTAssertEqual(SyncRule.whenSessionSyncIsOn.policy(sessionSyncIsOn: false), .never(.iCloudSessionSyncOff))

        let allowed: [RecordKind] = SyncMapping.allowedKinds(flags: .defaults)
        XCTAssertEqual(allowed, [])
        let deviceOnly: [RecordKind] = SyncMapping.deviceOnlyKinds
        XCTAssertTrue(deviceOnly.contains(.driftReport))
    }

    /// What the repo-wide policy tests are told they can assert (contract C5: "PHI never syncs; camera data
    /// only with iCloudSessionSync; flag default off; mapping exhaustive").
    func testTheRepoWidePolicyAssertionsHoldThroughThePublicSurface() {
        XCTAssertTrue(SyncMapping.allowedKinds(flags: .defaults).isEmpty)
        XCTAssertFalse(SyncMapping.gatingFlag.defaultValue)
        for kind in RecordKind.allCases {
            if kind.isPersonalHealthInformation {
                XCTAssertTrue(SyncMapping.rule(for: kind).isDeviceOnly, kind.rawValue)
            }
            if kind.origin == .camera {
                XCTAssertEqual(SyncMapping.rule(for: kind), .whenSessionSyncIsOn, kind.rawValue)
            }
        }
    }

    func testReasonsAndStatusesAreUsableFromOutsideThePackage() throws {
        for reason in SyncBlockReason.allCases {
            XCTAssertFalse(reason.explanation.isEmpty, reason.rawValue)
            XCTAssertEqual(SyncBlockReason(rawValue: reason.rawValue), reason)
            XCTAssertEqual(reason.isPermanent, reason != .iCloudSessionSyncOff, reason.rawValue)
            let decoded = try JSONDecoder().decode([SyncBlockReason].self, from: JSONEncoder().encode([reason]))
            XCTAssertEqual(decoded, [reason])
        }
        for status in SyncEngineStatus.allCases {
            let decoded = try JSONDecoder().decode([SyncEngineStatus].self, from: JSONEncoder().encode([status]))
            XCTAssertEqual(decoded, [status])
        }
        XCTAssertThrowsError(try JSONDecoder().decode([SyncBlockReason].self, from: Data(#"["somethingElse"]"#.utf8)))
    }

    func testPlanningIsUsableFromOutsideThePackage() throws {
        let id = try XCTUnwrap(UUID(uuidString: "7A0B1C2D-3E4F-4051-8263-748596A7B8C9"))
        var session = SyncRecordReference(kind: .session, id: id)
        XCTAssertEqual(session.kind, .session)
        XCTAssertEqual(session.identifier, id.uuidString)
        let pain = SyncRecordReference(kind: .painEntry, identifier: "entry-1")

        let planner = SyncPlanner(flags: FeatureFlags(overrides: [.iCloudSessionSync: true]))
        XCTAssertTrue(planner.flags.isEnabled(.iCloudSessionSync))
        let plan: SyncPlan = planner.plan(for: [session, pain])
        XCTAssertEqual(plan.recordsToSend, [session])
        XCTAssertEqual(plan.withheld, [WithheldRecord(reference: pain, reason: .painJournal)])
        XCTAssertEqual(plan.withheld.first?.reference, pain)
        XCTAssertEqual(plan.withheld.first?.reason, .painJournal)
        XCTAssertFalse(plan.sendsNothing)
        XCTAssertEqual(planner.allowedRecords(in: [pain, session, pain]), [session])

        // A reference is a plain value: relabelling it changes what the planner decides about it.
        session.kind = .painPattern
        session.identifier = "pattern-1"
        XCTAssertEqual(planner.plan(for: [session]).recordsToSend, [])
    }

    /// A reference whose stored kind is not a `RecordKind` cannot be decoded, so it cannot be planned at all.
    func testAReferenceWithAnUnknownKindDoesNotDecode() throws {
        let known = Data(#"{"kind":"shoe","identifier":"s1"}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(SyncRecordReference.self, from: known), SyncRecordReference(kind: .shoe, identifier: "s1"))
        for stored in [#"{"kind":"heartRate","identifier":"h1"}"#, #"{"kind":"Session","identifier":"s1"}"#, #"{"identifier":"s1"}"#] {
            XCTAssertThrowsError(try JSONDecoder().decode(SyncRecordReference.self, from: Data(stored.utf8)), stored)
        }
    }

    /// The composition root line for the MVP.
    func testTheDisabledEngineIsUsableBehindTheProtocolFromOutsideThePackage() async {
        let sync: any SyncEngineProviding = DisabledSyncEngine()
        let plan = SyncPlanner(flags: .defaults).plan(for: [SyncRecordReference(kind: .session, identifier: "s1")])
        let taken: [SyncRecordReference] = await sync.submit(plan)
        let status: SyncEngineStatus = await sync.status()
        let afterwards: SyncEngineStatus = await sync.synchronize()
        XCTAssertEqual(taken, [])
        XCTAssertEqual(status, .disabled)
        XCTAssertEqual(afterwards, .disabled)
    }

    /// Contract A.5: value types and `Sendable` by default. These lines fail to compile if a conformance goes.
    func testEveryPublicTypeIsSendableAndTheValueTypesKeepTheirConformances() {
        requireSendable(SyncPolicy.self)
        requireSendable(SyncRule.self)
        requireSendable(SyncBlockReason.self)
        requireSendable(SyncRecordReference.self)
        requireSendable(WithheldRecord.self)
        requireSendable(SyncPlan.self)
        requireSendable(SyncPlanner.self)
        requireSendable(SyncEngineStatus.self)
        requireSendable(DisabledSyncEngine.self)
        requireSendable((any SyncEngineProviding).self)

        requireHashable(SyncPolicy.self)
        requireHashable(SyncRule.self)
        requireHashable(SyncBlockReason.self)
        requireHashable(SyncRecordReference.self)
        requireHashable(WithheldRecord.self)

        requireCodable(SyncBlockReason.self)
        requireCodable(SyncRecordReference.self)
        requireCodable(SyncEngineStatus.self)
    }

    /// A plan is the only thing an engine accepts, so it must not be obtainable by decoding stored bytes:
    /// that would be a way round `SyncPlanner`. (That it has no public initializer is checked by a source scan.)
    func testAPlanCannotBeDecodedOrEncoded() {
        XCTAssertFalse((SyncPlan.self as Any.Type) is any Decodable.Type)
        XCTAssertFalse((SyncPlan.self as Any.Type) is any Encodable.Type)
    }
}
