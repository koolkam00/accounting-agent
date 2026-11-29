import Core
import XCTest
@testable import Coaching

final class DrillCoverageTests: XCTestCase {
    /// The MVP side metrics a Focus can land on: S1, S2, S3, S4, S5, S6, S7, S7.ratio, S8, S8.duty, each above
    /// or below its band.
    func testMVPSideFocusPairsAreTheExpectedTwenty() {
        let expected: Set<String> = ["S1", "S2", "S3", "S4", "S5", "S6", "S7", "S7.ratio", "S8", "S8.duty"]
        XCTAssertEqual(Set(FocusCatalog.mvpSideTargets.map(\.metric.rawValue)), expected)
        XCTAssertEqual(FocusCatalog.mvpSideTargets.count, 20)
        XCTAssertEqual(FocusCatalog.eligibleTargets(flags: .defaults), FocusCatalog.mvpSideTargets,
                       "with default flags only the MVP side pairs are reachable")
    }

    /// Contract C1: S9, S11 and observation metrics are never a Focus; `elbowRange` only when small.
    func testFocusEligibilityFollowsTheRankingRules() {
        for metric in [MetricID.footStrikeAngle, .speed, .stepLength, .neckFlexion, .armCrossover] + MetricID.watchMetrics {
            XCTAssertTrue(FocusCatalog.eligibleDirections(for: metric).isEmpty, metric.rawValue)
        }
        XCTAssertEqual(FocusCatalog.eligibleDirections(for: .elbowRange), [.belowBand])
        XCTAssertEqual(FocusCatalog.allTargets.count, 39)
        XCTAssertEqual(Set(FocusCatalog.allTargets).count, FocusCatalog.allTargets.count)
    }

    /// "Every Focus-eligible (metric, direction) pair for the MVP side metrics must be targeted by at least
    /// 3 MVP drills, including at least one beginner drill."
    func testEveryMVPSideFocusPairHasAtLeastThreeMVPDrillsIncludingABeginnerDrill() throws {
        let library = try Fixture.library()
        for target in FocusCatalog.mvpSideTargets {
            let drills = library.drills(for: target, flags: .defaults)
            XCTAssertTrue(drills.allSatisfy { $0.release == .mvp })
            XCTAssertGreaterThanOrEqual(drills.count, 3, "\(target.metric.rawValue) \(target.direction.rawValue)")
            XCTAssertTrue(drills.contains { $0.level == .beginner }, "\(target.metric.rawValue) \(target.direction.rawValue): needs a beginner drill")
        }
    }

    /// Stronger than required: a beginner's plan can always progress through three different drills.
    func testEveryMVPSideFocusPairHasThreeBeginnerDrills() throws {
        let library = try Fixture.library()
        for target in FocusCatalog.mvpSideTargets {
            let beginner = library.drills(for: target, flags: .defaults).filter { $0.level == .beginner }
            XCTAssertGreaterThanOrEqual(beginner.count, 3, "\(target.metric.rawValue) \(target.direction.rawValue)")
        }
    }

    /// "The v1.1 set must also cover the v1.1 metrics (S10, S12.elbow, R1, R2, R3)."
    func testV11DrillSetCoversTheV11Metrics() throws {
        let library = try Fixture.library()
        let v11Drills = library.allDrills.filter { $0.release == .v1_1 }
        let v11Targets = FocusCatalog.allTargets.filter { $0.metric.release == .v1_1 }
        XCTAssertEqual(Set(v11Targets.map(\.metric.catalogCode)), ["S10", "S12", "S13", "R1", "R2", "R3"])
        for target in v11Targets {
            XCTAssertTrue(v11Drills.contains { $0.targets(target) },
                          "no v1.1 drill targets \(target.metric.rawValue) \(target.direction.rawValue)")
        }
        for code in ["S10", "S12.elbow", "R1.left", "R1.right", "R2.left", "R2.right", "R3"] {
            XCTAssertTrue(v11Drills.contains { $0.targets.contains { $0.metric.rawValue == code } }, code)
        }
    }

    func testEveryFocusEligiblePairHasDrillsWithAllFlagsOn() throws {
        let library = try Fixture.library()
        for target in FocusCatalog.eligibleTargets(flags: Fixture.allFlagsOn) {
            let drills = library.drills(for: target, flags: Fixture.allFlagsOn)
            XCTAssertGreaterThanOrEqual(drills.count, 2, "\(target.metric.rawValue) \(target.direction.rawValue)")
            XCTAssertTrue(drills.contains { $0.level == .beginner }, "\(target.metric.rawValue) \(target.direction.rawValue)")
        }
    }

    /// A v1.1 metric flag can be on while the 60-drill library is still off; the Focus must still get a drill.
    func testEveryFocusEligiblePairStillHasAnMVPDrillWhenTheExtendedLibraryIsOff() throws {
        let library = try Fixture.library()
        for target in FocusCatalog.eligibleTargets(flags: Fixture.metricFlagsOnLibraryOff) {
            XCTAssertFalse(library.drills(for: target, flags: Fixture.metricFlagsOnLibraryOff).isEmpty,
                           "\(target.metric.rawValue) \(target.direction.rawValue)")
        }
    }

    func testEveryDrillTargetIsAFocusEligiblePair() throws {
        for drill in try Fixture.library().allDrills {
            for target in drill.targets {
                XCTAssertTrue(FocusCatalog.isEligible(target), "\(drill.id) targets \(target.metric.rawValue) \(target.direction.rawValue)")
                XCTAssertNotEqual(target.metric, .footStrikeAngle)
                XCTAssertNotEqual(target.metric.source, .watch)
            }
            XCTAssertEqual(Set(drill.targets).count, drill.targets.count, "\(drill.id): duplicate target")
        }
    }

    /// MVP drills must be useful with default flags: each targets at least one MVP side pair.
    func testEveryMVPDrillTargetsAnMVPSidePair() throws {
        let mvpTargets = Set(FocusCatalog.mvpSideTargets)
        for drill in try Fixture.library().allDrills where drill.release == .mvp {
            XCTAssertFalse(mvpTargets.isDisjoint(with: drill.targets), drill.id)
        }
    }
}
