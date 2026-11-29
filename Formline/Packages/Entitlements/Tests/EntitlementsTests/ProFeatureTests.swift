import Core
import XCTest
@testable import Entitlements

/// Contract B5: "Entitlements — `Tier`, `ProFeature`, `EntitlementState`, `EntitlementProviding`,
/// `StaticEntitlementProvider`, `PaywallPolicy`, `SubscriptionOffer`, `PaywallDisclosure`" (names are binding).
/// Contract C7: "Pro: Form Drift trends + race reports + Fresh-vs-Tired, the full drill library and plans,
/// share-card customisation, and (v1.1) Shoe Test, Patterns, PDF, Coach mode."
final class ProFeatureTests: XCTestCase {
    /// The binding names, used as types. This test stops COMPILING when one of them is renamed or removed.
    func testTheEntryPointsTheContractNamesExist() {
        let names: [String] = [
            String(describing: Tier.self),
            String(describing: ProFeature.self),
            String(describing: EntitlementState.self),
            String(describing: (any EntitlementProviding).self),
            String(describing: StaticEntitlementProvider.self),
            String(describing: PaywallPolicy.self),
            String(describing: SubscriptionOffer.self),
            String(describing: PaywallDisclosure.self),
        ]
        XCTAssertEqual(names.count, 8)
        XCTAssertTrue(names.contains("ProFeature"))
        let provider: any EntitlementProviding = StaticEntitlementProvider()
        XCTAssertNotNil(provider as? StaticEntitlementProvider)
    }

    /// The Pro list of contract C7, written as the stored raw values so that a renamed case shows up here.
    private let proRawValues: [String] = [
        "formDrift", "raceReport", "freshVsTired", "fullDrillLibrary", "trainingPlans", "shareCardCustomisation",
        "shoeTest", "painPatterns", "pdfReport", "coachMode",
    ]

    /// The free list of contract C7 (plus the standard share card, which the MVP scope ships free).
    private let freeRawValues: [String] = [
        "capture", "analysis", "cameraMetrics", "focus", "confidence", "fullHistory", "compareSessions",
        "focusDrills", "shoes", "shareCard", "exportData", "deleteData",
    ]

    func testProFeatureIsExactlyTheProListOfTheContract() {
        XCTAssertEqual(ProFeature.allCases.map(\.rawValue), proRawValues)
        XCTAssertEqual(ProFeature.allCases.count, 10)
    }

    func testProFeatureAndAppFeatureDescribeTheSameSplit() {
        // Every ProFeature is a Pro AppFeature with the same raw value, in the same order …
        XCTAssertEqual(ProFeature.allCases.map(\.feature), AppFeature.proFeatures)
        for pro in ProFeature.allCases {
            XCTAssertEqual(pro.feature.rawValue, pro.rawValue)
            XCTAssertEqual(pro.feature.requiredTier, .pro, "\(pro)")
            XCTAssertEqual(ProFeature(pro.feature), pro)
            XCTAssertEqual(pro.feature.proFeature, pro)
        }
        // … and no free feature can be turned into one.
        XCTAssertEqual(AppFeature.allCases.filter { $0.proFeature == nil }.map(\.rawValue), freeRawValues)
        for feature in AppFeature.allCases {
            XCTAssertEqual(feature.proFeature == nil, feature.requiredTier == .free, "\(feature)")
            XCTAssertEqual(ProFeature(feature) == nil, freeRawValues.contains(feature.rawValue), "\(feature)")
        }
        XCTAssertEqual(AppFeature.allCases.count, proRawValues.count + freeRawValues.count)
        XCTAssertEqual(Set(proRawValues).intersection(freeRawValues), [])
    }

    func testProFeatureForwardsNamesFlagsAndRelease() {
        for pro in ProFeature.allCases {
            XCTAssertEqual(pro.displayName, pro.feature.displayName)
            XCTAssertEqual(pro.summary, pro.feature.summary)
            XCTAssertEqual(pro.requiredFlags, pro.feature.requiredFlags)
            XCTAssertEqual(pro.release, pro.feature.release)
        }
        XCTAssertEqual(ProFeature.allCases.filter { $0.release == .v1_1 }, [.shoeTest, .painPatterns, .pdfReport, .coachMode])
        XCTAssertEqual(ProFeature.painPatterns.requiredFlags, [.painJournal, .painPatterns])
        for pro in ProFeature.allCases where pro.release == .mvp {
            XCTAssertEqual(pro.requiredFlags, [], "\(pro)")
        }
        for pro in ProFeature.allCases where pro.release == .v1_1 {
            XCTAssertFalse(pro.requiredFlags.isEmpty, "a v1.1 feature is always behind a flag: \(pro)")
            for flag in pro.requiredFlags {
                XCTAssertFalse(flag.defaultValue, "\(flag) must default to off")
                XCTAssertEqual(flag.release, .v1_1)
            }
        }
    }

    /// The two enums encode to the same JSON, so a stored `ProFeature` can be read back as an `AppFeature`.
    func testProFeatureAndAppFeatureShareTheirEncoding() throws {
        for pro in ProFeature.allCases {
            let data = try JSONEncoder().encode([pro])
            XCTAssertEqual(try JSONDecoder().decode([AppFeature].self, from: data), [pro.feature])
            XCTAssertEqual(try JSONDecoder().decode([ProFeature].self, from: data), [pro])
        }
        let free = try JSONEncoder().encode([AppFeature.capture])
        XCTAssertThrowsError(try JSONDecoder().decode([ProFeature].self, from: free), "a free feature is not a ProFeature")
    }

    /// Asked about a `ProFeature`, the gate never says "available" to a free runner and never hides an MVP one.
    func testTheGateTreatsEveryProFeatureAsPro() {
        let allOn = FeatureFlags(overrides: Dictionary(uniqueKeysWithValues: FeatureFlag.allCases.map { ($0, true) }))
        let subscriber = EntitlementState.pro(productID: ProProduct.monthly.productID, expiresAt: nil)
        for pro in ProFeature.allCases {
            XCTAssertEqual(EntitlementGate.access(to: pro.feature, state: .free, flags: allOn), .requiresPro, "\(pro)")
            XCTAssertEqual(EntitlementGate.access(to: pro.feature, state: subscriber, flags: allOn), .available, "\(pro)")
            let byDefault = EntitlementGate.access(to: pro.feature, state: .free, flags: .defaults)
            XCTAssertEqual(byDefault, pro.release == .mvp ? .requiresPro : .notReleased, "\(pro)")
            XCTAssertEqual(PaywallPolicy.decide(PaywallContext(hasSeenFirstResult: true, isCaptureInProgress: false,
                                                               isAnalysisInProgress: false,
                                                               trigger: .proFeatureTapped(pro.feature))), .present)
        }
        XCTAssertEqual(EntitlementGate.paywallFeatures(flags: allOn).compactMap(\.proFeature), ProFeature.allCases)
        XCTAssertEqual(EntitlementGate.paywallFeatures(flags: .defaults).compactMap(\.proFeature),
                       ProFeature.allCases.filter { $0.release == .mvp })
    }

    /// Spec §2.2.8: "unlimited free core analysis and all history free". Whatever the tier and whatever the
    /// flags, the free list is always a subset of what is available; checked on 500 random flag sets.
    func testTheFreeCoreIsAvailableUnderRandomFlagsOnEveryTier() {
        var random = ReviewRandom(seed: 0xF4EE_C04E)
        let states: [EntitlementState] = [
            .free,
            .pro(productID: ProProduct.annual.productID, expiresAt: nil),
            .proTrial(productID: ProProduct.annual.productID, trialEndsAt: Date(timeIntervalSince1970: 1_800_000_000)),
        ]
        for _ in 0..<500 {
            var overrides: [FeatureFlag: Bool] = [:]
            for flag in FeatureFlag.allCases where random.chance(2, in: 3) {
                overrides[flag] = random.chance(1, in: 2)
            }
            let flags = FeatureFlags(overrides: overrides)
            for state in states {
                let available = EntitlementGate.availableFeatures(state: state, flags: flags).map(\.rawValue)
                XCTAssertEqual(available.filter(freeRawValues.contains), freeRawValues)
                if state.tier == .free {
                    XCTAssertEqual(available, freeRawValues, "a free runner gets the free core and nothing else")
                }
            }
        }
    }
}
