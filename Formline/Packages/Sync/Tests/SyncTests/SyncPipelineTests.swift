import Core
import Sync   // deliberately not @testable: an engine written outside the package gets no more than this
import XCTest

/// A stand-in for the v1.1 engine, written the way an outside module would have to write one: it takes on
/// everything a plan lets through and remembers it. It never sends anything anywhere.
private actor GreedyRecordingEngine: SyncEngineProviding {
    private(set) var takenOn: [SyncRecordReference] = []

    func status() async -> SyncEngineStatus { takenOn.isEmpty ? .idle : .syncing }

    func submit(_ plan: SyncPlan) async -> [SyncRecordReference] {
        takenOn += plan.recordsToSend
        return plan.recordsToSend
    }

    func synchronize() async -> SyncEngineStatus { .idle }
}

/// Planner and engine protocol together: what can reach an engine at all, under any flags.
final class SyncPipelineTests: XCTestCase {
    private func references(_ pending: [(kind: RecordKind, identifier: String)]) -> [SyncRecordReference] {
        pending.map { SyncRecordReference(kind: $0.kind, identifier: $0.identifier) }
    }

    // MARK: The planner against the oracle

    /// 2 000 seeded cases of random flags and random pending lists (with repeats). The plan is exactly the
    /// oracle's filter, in order, and every record lands on one side or the other.
    func testRandomPlansSendExactlyWhatTheSpecAllowsInTheOrderGiven() {
        var generator = SeededGenerator(seed: 0xF0_2026_11)
        var plansThatSend = 0
        for _ in 0..<2_000 {
            let flags = SpecOracle.randomFlags(using: &generator)
            let pending = references(SpecOracle.randomPending(using: &generator))
            let planner = SyncPlanner(flags: flags)
            let plan = planner.plan(for: pending)
            let context = SpecOracle.describe(flags)

            XCTAssertEqual(plan.recordsToSend, pending.filter { SpecOracle.isAllowed($0.kind, under: flags) == true }, context)
            XCTAssertEqual(plan.withheld.map(\.reference), pending.filter { SpecOracle.isAllowed($0.kind, under: flags) == false }, context)
            XCTAssertEqual(plan.recordsToSend.count + plan.withheld.count, pending.count, context)
            XCTAssertEqual(plan.sendsNothing, plan.recordsToSend.isEmpty, context)
            XCTAssertEqual(planner.allowedRecords(in: pending), plan.recordsToSend, context)

            // Guideline 5.1.3(ii): nothing health-derived, nothing from the pain journal, and no body measurements.
            XCTAssertFalse(plan.recordsToSend.contains { $0.kind.isPersonalHealthInformation || $0.kind == .runnerProfile }, context)
            // Every reason given for a health record is a permanent one.
            for withheld in plan.withheld where withheld.reference.kind.isPersonalHealthInformation {
                XCTAssertTrue(withheld.reason.isPermanent, "\(withheld.reference.kind.rawValue) under \(context)")
            }

            // Planning what a plan already let through changes nothing, and withholds nothing.
            let again = planner.plan(for: plan.recordsToSend)
            XCTAssertEqual(again.recordsToSend, plan.recordsToSend, context)
            XCTAssertEqual(again.withheld, [], context)

            // With only the gating flag turned off, the same list sends nothing.
            let off = SyncPlanner(flags: flags.setting(.iCloudSessionSync, to: false)).plan(for: pending)
            XCTAssertEqual(off.recordsToSend, [], context)
            XCTAssertEqual(off.withheld.map(\.reference), pending, context)

            if !plan.sendsNothing { plansThatSend += 1 }
        }
        XCTAssertGreaterThan(plansThatSend, 300, "the sample must include plans that do send something")
    }

    // MARK: What reaches an engine

    /// "Never store personal health information in iCloud": an engine that takes everything it is offered,
    /// fed a record of every kind under hundreds of flag snapshots, ends up holding no health record at all.
    func testAGreedyEngineNeverReceivesPersonalHealthInformationUnderAnyFlags() async {
        let engine: any SyncEngineProviding = GreedyRecordingEngine()
        let oneOfEveryKind = RecordKind.allCases.map { SyncRecordReference(kind: $0, identifier: "only-" + $0.rawValue) }
        var generator = SeededGenerator(seed: 0xE9_61_9E)
        var snapshots: [FeatureFlags] = [.defaults, FeatureFlags(overrides: [.iCloudSessionSync: true])]
        for _ in 0..<600 { snapshots.append(SpecOracle.randomFlags(using: &generator)) }

        var received: [SyncRecordReference] = []
        var expected: [SyncRecordReference] = []
        for flags in snapshots {
            received += await engine.submit(SyncPlanner(flags: flags).plan(for: oneOfEveryKind))
            expected += oneOfEveryKind.filter { SpecOracle.isAllowed($0.kind, under: flags) == true }
        }

        XCTAssertEqual(received, expected)
        XCTAssertFalse(received.isEmpty, "the engine under test did take records on")
        XCTAssertEqual(received.filter { $0.kind.isPersonalHealthInformation }, [])
        XCTAssertEqual(received.filter { $0.kind.origin == .healthKit || $0.kind.origin == .painJournal }, [])
        XCTAssertFalse(received.contains { $0.kind == .runnerProfile })
        XCTAssertEqual(Set(received.map(\.kind.rawValue)), Set(SpecOracle.mayLeaveTheDeviceWhileSessionSyncIsOn.filter(\.value).keys))
        let status = await engine.status()
        XCTAssertEqual(status, .syncing, "the stand-in really kept what it was given")
    }

    /// The MVP's composition root: with the shipping flags even a greedy engine receives nothing, and the
    /// engine the MVP actually uses takes nothing even from a plan that allows records.
    func testWithShippingFlagsNothingReachesAnyEngine() async {
        let everything = RecordKind.allCases.flatMap { kind in
            (0..<3).map { SyncRecordReference(kind: kind, identifier: "\(kind.rawValue)-\($0)") }
        }
        let greedy = GreedyRecordingEngine()
        let taken = await greedy.submit(SyncPlanner(flags: .defaults).plan(for: everything))
        XCTAssertEqual(taken, [])
        let greedyStatus = await greedy.status()
        XCTAssertEqual(greedyStatus, .idle)

        let shipping: any SyncEngineProviding = DisabledSyncEngine()
        let permissive = SyncPlanner(flags: FeatureFlags(overrides: [.iCloudSessionSync: true])).plan(for: everything)
        XCTAssertFalse(permissive.sendsNothing)
        let takenByShipping = await shipping.submit(permissive)
        XCTAssertEqual(takenByShipping, [])
        let afterSync = await shipping.synchronize()
        XCTAssertEqual(afterSync, .disabled)
    }

    // MARK: Strict concurrency

    /// The planner and its plans are values that may cross task boundaries: planned from eight tasks at once,
    /// the same input gives the same plan.
    func testPlanningFromSeveralTasksAtOnceGivesTheSamePlan() async {
        let pending = RecordKind.allCases.map { SyncRecordReference(kind: $0, identifier: $0.rawValue) }
        let planner = SyncPlanner(flags: FeatureFlags(overrides: [.iCloudSessionSync: true, .painJournal: true]))
        let reference = planner.plan(for: pending)

        let plans = await withTaskGroup(of: SyncPlan.self, returning: [SyncPlan].self) { group in
            for _ in 0..<8 {
                group.addTask { planner.plan(for: pending) }
            }
            var collected: [SyncPlan] = []
            for await plan in group { collected.append(plan) }
            return collected
        }
        XCTAssertEqual(plans.count, 8)
        for plan in plans { XCTAssertEqual(plan, reference) }
    }
}
