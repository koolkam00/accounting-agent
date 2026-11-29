import Core
import XCTest
@testable import Sync

final class SyncPlannerTests: XCTestCase {
    private let syncOn = FeatureFlags(overrides: [.iCloudSessionSync: true])

    /// One pending record of every kind, in `RecordKind.allCases` order, with fixed identifiers.
    private var oneOfEveryKind: [SyncRecordReference] {
        RecordKind.allCases.enumerated().map { index, kind in
            SyncRecordReference(kind: kind, identifier: "record-\(index)")
        }
    }

    /// With defaults nothing at all is allowed: the MVP sends nothing.
    func testWithDefaultFlagsNothingIsPlannedForSending() {
        for flags in [FeatureFlags.defaults, FlagCases.allOff.flags] {
            let planner = SyncPlanner(flags: flags)
            let plan = planner.plan(for: oneOfEveryKind)
            XCTAssertEqual(plan.recordsToSend, [])
            XCTAssertTrue(plan.sendsNothing)
            XCTAssertEqual(plan.withheld.map(\.reference), oneOfEveryKind)
            XCTAssertEqual(planner.allowedRecords(in: oneOfEveryKind), [])
        }
    }

    func testWithSessionSyncOnOnlyTheFlagGatedKindsAreSentInTheOrderGiven() {
        let planner = SyncPlanner(flags: syncOn)
        let plan = planner.plan(for: oneOfEveryKind)
        XCTAssertEqual(plan.recordsToSend, oneOfEveryKind.filter { ExpectedKinds.flagGated.contains($0.kind) })
        XCTAssertEqual(plan.withheld.map(\.reference), oneOfEveryKind.filter { ExpectedKinds.deviceOnly.contains($0.kind) })
        XCTAssertFalse(plan.sendsNothing)
        XCTAssertEqual(planner.allowedRecords(in: oneOfEveryKind), plan.recordsToSend)
        XCTAssertEqual(Set(plan.recordsToSend.map(\.kind)), Set(ExpectedKinds.flagGated))
    }

    /// Guideline 5.1.3(ii): personal health information is in no plan's send list, under any flag combination.
    func testPersonalHealthInformationIsNeverPlannedForSendingUnderAnyFlagCombination() {
        let pending = oneOfEveryKind
        for flagCase in FlagCases.all {
            let plan = SyncPlanner(flags: flagCase.flags).plan(for: pending)
            XCTAssertEqual(plan.recordsToSend.filter { $0.kind.isPersonalHealthInformation }, [], flagCase.name)
            XCTAssertFalse(plan.recordsToSend.contains { $0.kind == .runnerProfile }, flagCase.name)
            XCTAssertTrue(plan.recordsToSend.allSatisfy { ExpectedKinds.flagGated.contains($0.kind) }, flagCase.name)
            if !flagCase.flags.isEnabled(.iCloudSessionSync) {
                XCTAssertEqual(plan.recordsToSend, [], flagCase.name)
            }
        }
    }

    func testWithheldRecordsCarryTheMappingsReason() {
        let withFlagOn = SyncPlanner(flags: syncOn).plan(for: oneOfEveryKind)
        for withheld in withFlagOn.withheld {
            XCTAssertEqual(SyncPolicy.never(withheld.reason), SyncMapping.policy(for: withheld.reference.kind, flags: syncOn))
            XCTAssertTrue(withheld.reason.isPermanent, "\(withheld.reference.kind)")
        }
        let withDefaults = SyncPlanner(flags: .defaults).plan(for: oneOfEveryKind)
        let reasons = Dictionary(uniqueKeysWithValues: withDefaults.withheld.map { ($0.reference.kind, $0.reason) })
        XCTAssertEqual(reasons.count, RecordKind.allCases.count)
        XCTAssertEqual(reasons[.session], .iCloudSessionSyncOff)
        XCTAssertEqual(reasons[.sessionVideo], .iCloudSessionSyncOff)
        XCTAssertEqual(reasons[.shoe], .iCloudSessionSyncOff)
        XCTAssertEqual(reasons[.driftReport], .healthKitDerived)
        XCTAssertEqual(reasons[.workoutShoeTag], .healthKitDerived)
        XCTAssertEqual(reasons[.painEntry], .painJournal)
        XCTAssertEqual(reasons[.runnerProfile], .bodyMeasurements)
    }

    /// Every pending record ends up in exactly one of the two lists; nothing is dropped and nothing is added.
    func testEveryPendingRecordIsEitherSentOrWithheld() {
        let pending = oneOfEveryKind + oneOfEveryKind.reversed()
        for flags in [FeatureFlags.defaults, syncOn, FlagCases.allOn.flags] {
            let plan = SyncPlanner(flags: flags).plan(for: pending)
            XCTAssertEqual(plan.recordsToSend.count + plan.withheld.count, pending.count)
            XCTAssertTrue(Set(plan.recordsToSend).isDisjoint(with: plan.withheld.map(\.reference)))
            XCTAssertEqual(Set(plan.recordsToSend).union(plan.withheld.map(\.reference)), Set(pending))
        }
    }

    func testOrderAndRepeatsAreKept() {
        let session = SyncRecordReference(kind: .session, identifier: "a")
        let shoe = SyncRecordReference(kind: .shoe, identifier: "b")
        let pain = SyncRecordReference(kind: .painEntry, identifier: "c")
        let pending = [shoe, pain, session, shoe, pain, session, session]
        let plan = SyncPlanner(flags: syncOn).plan(for: pending)
        XCTAssertEqual(plan.recordsToSend, [shoe, session, shoe, session, session])
        XCTAssertEqual(plan.withheld, [WithheldRecord(reference: pain, reason: .painJournal), WithheldRecord(reference: pain, reason: .painJournal)])
    }

    func testAnEmptyListGivesAnEmptyPlan() {
        for flags in [FeatureFlags.defaults, syncOn] {
            let plan = SyncPlanner(flags: flags).plan(for: [])
            XCTAssertEqual(plan.recordsToSend, [])
            XCTAssertEqual(plan.withheld, [])
            XCTAssertTrue(plan.sendsNothing)
        }
    }

    func testThePlannerUsesTheSnapshotItWasGiven() {
        let planner = SyncPlanner(flags: syncOn)
        XCTAssertEqual(planner.flags, syncOn)
        XCTAssertNotEqual(SyncPlanner(flags: .defaults).plan(for: oneOfEveryKind), planner.plan(for: oneOfEveryKind))
        // Same snapshot, same input: same plan.
        XCTAssertEqual(SyncPlanner(flags: syncOn).plan(for: oneOfEveryKind), planner.plan(for: oneOfEveryKind))
    }

    // MARK: References

    func testAReferenceHoldsAKindAndAnIdentifierAndNothingElse() throws {
        let id = try XCTUnwrap(UUID(uuidString: "0F3C9E2A-5B7D-4E61-9A10-2C4D6E8F0A1B"))
        let reference = SyncRecordReference(kind: .session, id: id)
        XCTAssertEqual(reference, SyncRecordReference(kind: .session, identifier: "0F3C9E2A-5B7D-4E61-9A10-2C4D6E8F0A1B"))
        XCTAssertNotEqual(reference, SyncRecordReference(kind: .sessionVideo, id: id), "the kind is part of the identity")
        XCTAssertEqual(Mirror(reflecting: reference).children.compactMap(\.label), ["kind", "identifier"])

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(reference)
        XCTAssertEqual(String(decoding: data, as: UTF8.self), #"{"identifier":"0F3C9E2A-5B7D-4E61-9A10-2C4D6E8F0A1B","kind":"session"}"#)
        XCTAssertEqual(try JSONDecoder().decode(SyncRecordReference.self, from: data), reference)
    }
}
