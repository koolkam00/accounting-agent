import Core
import XCTest
@testable import Sync

/// The MVP ships no sync: the only engine does nothing and reports `.disabled`.
final class DisabledSyncEngineTests: XCTestCase {
    private var everythingPending: [SyncRecordReference] {
        RecordKind.allCases.enumerated().map { index, kind in SyncRecordReference(kind: kind, identifier: "record-\(index)") }
    }

    func testItReportsDisabled() async {
        let engine = DisabledSyncEngine()
        let status = await engine.status()
        XCTAssertEqual(status, .disabled)
    }

    /// Even a plan made with every flag on, which does allow records, is not taken on.
    func testItTakesOnNothingEvenWhenThePlanAllowsRecords() async {
        let engine = DisabledSyncEngine()
        let plan = SyncPlanner(flags: FlagCases.allOn.flags).plan(for: everythingPending)
        XCTAssertFalse(plan.sendsNothing, "the plan under test must have something to send")

        let taken = await engine.submit(plan)
        XCTAssertEqual(taken, [])
        let status = await engine.status()
        XCTAssertEqual(status, .disabled)
    }

    func testSynchronizeDoesNothingAndStaysDisabled() async {
        let engine = DisabledSyncEngine()
        await engine.submit(SyncPlanner(flags: FlagCases.allOn.flags).plan(for: everythingPending))
        let afterFirst = await engine.synchronize()
        let afterSecond = await engine.synchronize()
        XCTAssertEqual(afterFirst, .disabled)
        XCTAssertEqual(afterSecond, .disabled)
        let status = await engine.status()
        XCTAssertEqual(status, .disabled)
    }

    func testItBehavesTheSameBehindTheProtocol() async {
        let engine: any SyncEngineProviding = DisabledSyncEngine()
        let plan = SyncPlanner(flags: FeatureFlags(overrides: [.iCloudSessionSync: true])).plan(for: everythingPending)
        let taken = await engine.submit(plan)
        let afterSync = await engine.synchronize()
        let status = await engine.status()
        XCTAssertEqual(taken, [])
        XCTAssertEqual(afterSync, .disabled)
        XCTAssertEqual(status, .disabled)
    }

    /// It keeps nothing: there is no stored state for a record, a flag or a connection to live in.
    func testItHasNoStoredState() {
        XCTAssertEqual(MemoryLayout<DisabledSyncEngine>.size, 0)
        XCTAssertEqual(Mirror(reflecting: DisabledSyncEngine()).children.count, 0)
    }

    func testStatusValuesArePinned() {
        XCTAssertEqual(SyncEngineStatus.allCases.map(\.rawValue), ["disabled", "idle", "syncing", "unavailable"])
    }
}
