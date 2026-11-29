import Core
import FormlineResources
import XCTest
@testable import Coaching

final class DrillLibraryTests: XCTestCase {
    // MARK: - The bundled library

    /// Spec §2.3: "40 drills" for the MVP, "60 drills" in v1.1.
    func testBundledLibraryHasExactly40MVPDrillsAnd20MoreForV11() throws {
        let library = try Fixture.library()
        XCTAssertEqual(library.allDrills.filter { $0.release == .mvp }.count, 40)
        XCTAssertEqual(library.allDrills.filter { $0.release == .v1_1 }.count, 20)
        XCTAssertEqual(library.allDrills.count, 60)
        XCTAssertGreaterThanOrEqual(library.version, 1)
    }

    func testIDsAreUniqueAndKebabCase() throws {
        let library = try Fixture.library()
        let ids = library.allDrills.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "drill ids must be unique")
        for id in ids {
            XCTAssertTrue(DrillValidator.isKebabCase(id), "\(id) is not kebab-case")
        }
    }

    /// The extra 20 drills only appear when flag `extendedDrillLibrary` is on (off by default).
    func testFlagOffHidesV11Drills() throws {
        let library = try Fixture.library()
        XCTAssertFalse(FeatureFlags.defaults.isEnabled(.extendedDrillLibrary))
        let shipped = library.drills(flags: .defaults)
        XCTAssertEqual(shipped.count, 40)
        XCTAssertTrue(shipped.allSatisfy { $0.release == .mvp })

        let extended = library.drills(flags: FeatureFlags.defaults.setting(.extendedDrillLibrary, to: true))
        XCTAssertEqual(extended.count, 60)
        XCTAssertEqual(extended.map(\.id), library.allDrills.map(\.id), "file order is kept")
    }

    func testFlagOffHidesV11DrillsFromFocusLookups() throws {
        let library = try Fixture.library()
        for target in FocusCatalog.allTargets {
            XCTAssertTrue(library.drills(for: target, flags: Fixture.metricFlagsOnLibraryOff).allSatisfy { $0.release == .mvp })
        }
        let armSwing = FocusTarget(metric: .elbowRange, direction: .belowBand)
        XCTAssertTrue(library.drills(for: armSwing, flags: Fixture.allFlagsOn).contains { $0.release == .v1_1 })
    }

    func testLookupByID() throws {
        let library = try Fixture.library()
        XCTAssertEqual(library.drill(id: "a-march")?.title, "A-March")
        XCTAssertEqual(library.drill(id: "clamshell")?.release, .v1_1, "lookup works whatever the release")
        XCTAssertNil(library.drill(id: "does-not-exist"))
        for drill in library.allDrills {
            XCTAssertEqual(library.drill(id: drill.id), drill)
        }
    }

    func testEveryDrillHasTheRequiredShape() throws {
        let library = try Fixture.library()
        for drill in library.allDrills {
            XCTAssertTrue((3...6).contains(drill.steps.count), "\(drill.id): 3–6 steps")
            XCTAssertTrue((1...20).contains(drill.minutes), "\(drill.id): minutes")
            XCTAssertFalse(drill.targets.isEmpty, "\(drill.id): targets")
            XCTAssertEqual(drill.media, drill.id + ".mp4", "\(drill.id): media is a file name in Drills/Media")
            XCTAssertFalse(drill.media.contains("/"), "\(drill.id): media is a bare file name")
            XCTAssertFalse(drill.dosage.isEmpty)
            XCTAssertFalse(drill.cue.isEmpty)
            // One sentence: a single full stop, at the very end.
            XCTAssertTrue(drill.summary.hasSuffix("."), "\(drill.id): summary ends with a full stop")
            XCTAssertEqual(drill.summary.filter { $0 == "." || $0 == "!" || $0 == "?" }.count, 1, "\(drill.id): summary is one sentence")
            for step in drill.steps {
                XCTAssertLessThanOrEqual(step.count, 130, "\(drill.id): steps are short: \(step)")
            }
        }
    }

    /// Library invariant behind the beginner session cap: three beginner drills always fit in 12 minutes.
    func testBeginnerDrillsAreAtMostFourMinutes() throws {
        for drill in try Fixture.library().allDrills where drill.level == .beginner {
            XCTAssertLessThanOrEqual(drill.minutes, 4, drill.id)
        }
    }

    func testDrillsForAFocusItemAreEasiestFirstThenFileOrder() throws {
        let library = try Fixture.library()
        let item = Fixture.focusItem(FocusTarget(metric: .footLandingDistance, direction: .aboveBand))
        let drills = library.drills(for: item, flags: .defaults)
        XCTAssertEqual(drills.map(\.level), drills.map(\.level).sorted())
        XCTAssertEqual(drills.first?.id, "metronome-run")
        let fileOrder = library.allDrills.map(\.id)
        for level in DrillLevel.allCases {
            let positions = drills.filter { $0.level == level }.compactMap { fileOrder.firstIndex(of: $0.id) }
            XCTAssertEqual(positions, positions.sorted(), "file order within \(level)")
        }
        XCTAssertTrue(drills.allSatisfy { $0.targets(FocusTarget(item)) })
    }

    func testCategoriesAndLevelsAreAllUsed() throws {
        let library = try Fixture.library()
        XCTAssertEqual(Set(library.allDrills.map(\.category)), Set(DrillCategory.allCases))
        XCTAssertEqual(Set(library.drills(flags: .defaults).map(\.level)), Set(DrillLevel.allCases))
    }

    // MARK: - Validation errors

    private func json(drills: String) -> Data {
        Data(#"{ "version": 7, "drills": [\#(drills)] }"#.utf8)
    }

    private func record(id: String = "wall-lean", metric: String = "S6", direction: String = "belowBand",
                        steps: String = #"["Stand tall.", "Lean from the ankles.", "Step forward."]"#, minutes: Int = 3,
                        title: String = "Wall Lean", extraTarget: String = "") -> String {
        """
        { "id": "\(id)", "title": "\(title)", "summary": "A short lean.", "category": "technique", "level": "beginner",
          "minutes": \(minutes), "dosage": "3 × 10 s", "steps": \(steps), "cue": "Lean as one line.", "equipment": [],
          "treadmillFriendly": true, "targets": [{ "metric": "\(metric)", "direction": "\(direction)" }\(extraTarget)],
          "media": "\(id).mp4", "release": "mvp" }
        """
    }

    func testAValidFileDecodes() throws {
        let library = try DrillLibrary.decode(json(drills: record()))
        XCTAssertEqual(library.version, 7)
        XCTAssertEqual(library.allDrills.first?.targets, [FocusTarget(metric: .trunkLean, direction: .belowBand)])
    }

    func testDuplicateIDsAreRejected() {
        XCTAssertThrowsError(try DrillLibrary.decode(json(drills: record() + "," + record()))) { error in
            XCTAssertEqual(error as? DrillLibraryError, .duplicateID("wall-lean"))
        }
    }

    func testUnknownMetricKeysAreRejected() {
        XCTAssertThrowsError(try DrillLibrary.decode(json(drills: record(metric: "S99")))) { error in
            XCTAssertEqual(error as? DrillLibraryError, .unknownMetric(drillID: "wall-lean", key: "S99"))
        }
    }

    func testUnknownDirectionsAreRejected() {
        XCTAssertThrowsError(try DrillLibrary.decode(json(drills: record(direction: "sideways")))) { error in
            XCTAssertEqual(error as? DrillLibraryError, .unknownDirection(drillID: "wall-lean", value: "sideways"))
        }
    }

    /// "No pattern is correct… never recommend switching": a drill may not target foot strike (S9),
    /// nor any other metric that can never be a Focus.
    func testDrillsMayNotTargetMetricsThatAreNeverAFocus() {
        for key in ["S9", "S11", "S11.step", "S12.neck", "R4", "W1", "W2"] {
            XCTAssertThrowsError(try DrillLibrary.decode(json(drills: record(metric: key))), key) { error in
                guard case .ineligibleTarget(let drillID, let metric, _)? = error as? DrillLibraryError else {
                    return XCTFail("\(key): unexpected error \(error)")
                }
                XCTAssertEqual(drillID, "wall-lean")
                XCTAssertEqual(metric.rawValue, key)
            }
        }
        // Arm swing range is a Focus only when it is small, so only `belowBand` may be targeted.
        XCTAssertThrowsError(try DrillLibrary.decode(json(drills: record(metric: "S12.elbow", direction: "aboveBand"))))
        XCTAssertNoThrow(try DrillLibrary.decode(json(drills: record(metric: "S12.elbow", direction: "belowBand"))))
    }

    func testMalformedFilesAreRejected() {
        for data in [Data("not json".utf8), Data(#"{ "version": 1 }"#.utf8), json(drills: #"{ "id": "x" }"#),
                     json(drills: record().replacing("beginner", with: "expert"))] {
            XCTAssertThrowsError(try DrillLibrary.decode(data)) { error in
                guard case .malformed? = error as? DrillLibraryError else { return XCTFail("unexpected error \(error)") }
            }
        }
    }

    func testInvalidRecordsAreRejectedWithTheProblem() {
        let cases: [(String, DrillProblem)] = [
            (record(id: "Wall_Lean"), .idNotKebabCase),
            (record(id: "wall--lean"), .idNotKebabCase),
            (record(steps: #"["One.", "Two."]"#), .stepCountOutOfRange),
            (record(steps: #"["1.", "2.", "3.", "4.", "5.", "6.", "7."]"#), .stepCountOutOfRange),
            (record(minutes: 0), .minutesOutOfRange),
            (record(minutes: 45), .minutesOutOfRange),
            (record(title: " "), .emptyText),
            (record(extraTarget: #", { "metric": "S6", "direction": "belowBand" }"#), .duplicateTarget),
        ]
        for (text, problem) in cases {
            XCTAssertThrowsError(try DrillLibrary.decode(json(drills: text))) { error in
                guard case .invalidDrill(_, let found)? = error as? DrillLibraryError else {
                    return XCTFail("unexpected error \(error)")
                }
                XCTAssertEqual(found, problem)
            }
        }
        let noTargets = record().replacing(#"{ "metric": "S6", "direction": "belowBand" }"#, with: "")
        XCTAssertThrowsError(try DrillLibrary.decode(json(drills: noTargets))) { error in
            XCTAssertEqual(error as? DrillLibraryError, .invalidDrill(id: "wall-lean", problem: .noTargets))
        }
    }

    func testDrillRoundTripsThroughCodable() throws {
        let drill = try XCTUnwrap(Fixture.library().drill(id: "glute-bridge"))
        let decoded = try JSONDecoder().decode(Drill.self, from: JSONEncoder().encode(drill))
        XCTAssertEqual(decoded, drill)
    }
}
