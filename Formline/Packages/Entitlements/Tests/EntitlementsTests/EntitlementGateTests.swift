import Core
import XCTest
@testable import Entitlements

/// Contract C7: "Free forever: unlimited capture + analysis, all camera metrics, Focus, confidence, full history,
/// compare of two sessions, the Focus's drills, shoes, export/delete. Pro: Form Drift trends + race reports +
/// Fresh-vs-Tired, the full drill library and plans, share-card customisation, and (v1.1) Shoe Test, Patterns,
/// PDF, Coach mode."
final class EntitlementGateTests: XCTestCase {
    /// Written out by hand so the test does not borrow its expectations from the code under test.
    private let freeFeatures: [AppFeature] = [
        .capture, .analysis, .cameraMetrics, .focus, .confidence, .fullHistory, .compareSessions,
        .focusDrills, .shoes, .shareCard, .exportData, .deleteData,
    ]

    /// Pro feature → the flags that must all be on for it to exist.
    private let proFeatures: [AppFeature: [FeatureFlag]] = [
        .formDrift: [],
        .raceReport: [],
        .freshVsTired: [],
        .fullDrillLibrary: [],
        .trainingPlans: [],
        .shareCardCustomisation: [],
        .shoeTest: [.shoeTest],
        .painPatterns: [.painJournal, .painPatterns],
        .pdfReport: [.pdfReport],
        .coachMode: [.coachMode],
    ]

    private let pro = EntitlementState.pro(productID: ProProduct.annual.productID, expiresAt: nil)
    private let trial = EntitlementState.proTrial(productID: ProProduct.annual.productID, trialEndsAt: nil)

    // MARK: Flag combinations

    private func flags(_ isOn: (FeatureFlag) -> Bool) -> FeatureFlags {
        FeatureFlags(overrides: Dictionary(uniqueKeysWithValues: FeatureFlag.allCases.map { ($0, isOn($0)) }))
    }

    /// Defaults, all on, all off, every single flag flipped, every combination of the flags the gate reads (with
    /// all other flags on and off), and 2,000 fixed pseudo-random combinations of all flags.
    private func flagCombinations() -> [FeatureFlags] {
        var combinations: [FeatureFlags] = [.defaults, flags { _ in true }, flags { _ in false }]
        for flag in FeatureFlag.allCases {
            combinations.append(FeatureFlags.defaults.setting(flag, to: !flag.defaultValue))
        }
        let gateFlags: [FeatureFlag] = [.shoeTest, .painJournal, .painPatterns, .pdfReport, .coachMode]
        for mask in 0..<(1 << gateFlags.count) {
            for others in [true, false] {
                combinations.append(flags { flag in
                    guard let index = gateFlags.firstIndex(of: flag) else { return others }
                    return (mask >> index) & 1 == 1
                })
            }
        }
        let all = FeatureFlag.allCases
        XCTAssertLessThanOrEqual(all.count, 64, "the bit pattern below needs one bit per flag")
        for step in 1...2000 {
            let bits = UInt64(step) &* 0x9E37_79B9_7F4A_7C15
            combinations.append(flags { flag in
                let index = all.firstIndex(of: flag) ?? 0
                return (bits >> UInt64(index)) & 1 == 1
            })
        }
        return combinations
    }

    // MARK: The table itself

    func testEveryFeatureIsEitherFreeOrPro() {
        XCTAssertEqual(Set(freeFeatures).union(proFeatures.keys), Set(AppFeature.allCases))
        XCTAssertTrue(Set(freeFeatures).isDisjoint(with: proFeatures.keys))
        XCTAssertEqual(freeFeatures.count + proFeatures.count, AppFeature.allCases.count)
    }

    func testRequiredTierMatchesTheFreeVersusProSplit() {
        for feature in freeFeatures {
            XCTAssertEqual(feature.requiredTier, .free, "\(feature) must be free forever")
        }
        for feature in proFeatures.keys {
            XCTAssertEqual(feature.requiredTier, .pro, "\(feature) is a Pro feature")
        }
        XCTAssertEqual(AppFeature.freeFeatures, freeFeatures)
        XCTAssertEqual(Set(AppFeature.proFeatures), Set(proFeatures.keys))
    }

    func testRequiredFlagsAndReleaseOfEachProFeature() {
        for (feature, expectedFlags) in proFeatures {
            XCTAssertEqual(Set(feature.requiredFlags), Set(expectedFlags), "\(feature)")
            XCTAssertEqual(feature.release, expectedFlags.isEmpty ? .mvp : .v1_1, "\(feature)")
        }
        for feature in freeFeatures {
            XCTAssertEqual(feature.requiredFlags, [], "\(feature) is never behind a flag")
            XCTAssertEqual(feature.release, .mvp)
        }
    }

    func testPostMVPProFeaturesAreOffByDefault() {
        for feature in [AppFeature.shoeTest, .painPatterns, .pdfReport, .coachMode] {
            XCTAssertEqual(EntitlementGate.access(to: feature, state: pro, flags: .defaults), .notReleased, "\(feature)")
            for flag in feature.requiredFlags {
                XCTAssertFalse(flag.defaultValue, "\(flag) must default to off")
                XCTAssertEqual(flag.release, .v1_1)
            }
        }
    }

    // MARK: Free features

    /// "free features are available on .free under every flag combination"
    func testFreeFeaturesAreAvailableOnTheFreeTierUnderEveryFlagCombination() {
        let combinations = flagCombinations()
        XCTAssertGreaterThan(combinations.count, 2000)
        for flags in combinations {
            for feature in freeFeatures {
                XCTAssertTrue(EntitlementGate.isAvailable(feature, state: .free, flags: flags), "\(feature) with \(flags.overrides)")
                XCTAssertEqual(EntitlementGate.access(to: feature, state: .free, flags: flags), .available)
            }
        }
    }

    func testFreeFeaturesStayAvailableOnProAndInATrial() {
        for flags in [FeatureFlags.defaults, flags { _ in true }, flags { _ in false }] {
            for feature in freeFeatures {
                XCTAssertTrue(EntitlementGate.isAvailable(feature, state: pro, flags: flags))
                XCTAssertTrue(EntitlementGate.isAvailable(feature, state: trial, flags: flags))
            }
        }
    }

    // MARK: Pro features

    /// "Pro features need .pro"
    func testProFeaturesAreNeverAvailableOnTheFreeTier() {
        for flags in flagCombinations() {
            for feature in proFeatures.keys {
                XCTAssertFalse(EntitlementGate.isAvailable(feature, state: .free, flags: flags), "\(feature) with \(flags.overrides)")
            }
        }
    }

    func testProFeaturesOpenOnProExactlyWhenTheirFlagsAreOn() {
        for flags in flagCombinations() {
            for (feature, requiredFlags) in proFeatures {
                let released = requiredFlags.allSatisfy { flags.isEnabled($0) }
                XCTAssertEqual(EntitlementGate.isAvailable(feature, state: pro, flags: flags), released, "\(feature)")
                XCTAssertEqual(EntitlementGate.isAvailable(feature, state: trial, flags: flags), released, "a trial is Pro")
                XCTAssertEqual(EntitlementGate.access(to: feature, state: pro, flags: flags), released ? .available : .notReleased)
                XCTAssertEqual(EntitlementGate.access(to: feature, state: .free, flags: flags), released ? .requiresPro : .notReleased)
            }
        }
    }

    func testPatternsNeedBothThePainJournalAndThePatternsFlag() {
        let onlyPatterns = FeatureFlags(overrides: [.painPatterns: true])
        let onlyJournal = FeatureFlags(overrides: [.painJournal: true])
        let both = FeatureFlags(overrides: [.painJournal: true, .painPatterns: true])
        XCTAssertEqual(EntitlementGate.access(to: .painPatterns, state: pro, flags: onlyPatterns), .notReleased)
        XCTAssertEqual(EntitlementGate.access(to: .painPatterns, state: pro, flags: onlyJournal), .notReleased)
        XCTAssertEqual(EntitlementGate.access(to: .painPatterns, state: pro, flags: both), .available)
    }

    // MARK: Lists

    func testAvailableFeaturesOnTheFreeTierAreExactlyTheFreeFeatures() {
        for flags in [FeatureFlags.defaults, flags { _ in true }, flags { _ in false }] {
            XCTAssertEqual(EntitlementGate.availableFeatures(state: .free, flags: flags), freeFeatures)
        }
        XCTAssertEqual(EntitlementGate.availableFeatures(state: pro, flags: flags { _ in true }), AppFeature.allCases)
    }

    func testPaywallListsOnlyProFeaturesThatExistInThisBuild() {
        let mvp: [AppFeature] = [.formDrift, .raceReport, .freshVsTired, .fullDrillLibrary, .trainingPlans, .shareCardCustomisation]
        XCTAssertEqual(EntitlementGate.paywallFeatures(flags: .defaults), mvp)
        XCTAssertEqual(EntitlementGate.paywallFeatures(flags: flags { _ in false }), mvp)
        XCTAssertEqual(EntitlementGate.paywallFeatures(flags: flags { _ in true }), AppFeature.proFeatures)
        XCTAssertEqual(
            EntitlementGate.paywallFeatures(flags: FeatureFlags(overrides: [.pdfReport: true])),
            mvp + [.pdfReport]
        )
    }

    // MARK: Tier

    func testTierOrdering() {
        XCTAssertLessThan(Tier.free, Tier.pro)
        XCTAssertTrue(Tier.pro.includes(.free))
        XCTAssertTrue(Tier.pro.includes(.pro))
        XCTAssertTrue(Tier.free.includes(.free))
        XCTAssertFalse(Tier.free.includes(.pro))
    }
}
