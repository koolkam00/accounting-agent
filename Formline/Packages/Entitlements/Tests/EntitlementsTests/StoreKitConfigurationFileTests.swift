import Core
import XCTest
@testable import Entitlements

/// Contract C5: "no weekly plan in the StoreKit file". Contract C7: "Products: monthly and annual auto-renewing
/// subscriptions in one group, optional 7-day free trial on annual. No weekly plan …"
///
/// Note for anyone scanning the file as text: Xcode writes a 7-day free trial as `"subscriptionPeriod" : "P1W"`
/// inside `introductoryOffer`. That is the TRIAL length. A weekly PLAN would be
/// `"recurringSubscriptionPeriod" : "P1W"`, which is what these tests forbid.
final class StoreKitConfigurationFileTests: XCTestCase {
    func testTheFileParsesAsAStoreKitConfiguration() throws {
        let file = try StoreKitConfigurationFile.load()
        XCTAssertEqual(file.url.lastPathComponent, "Formline.storekit")
        XCTAssertEqual(file.url.deletingLastPathComponent().lastPathComponent, "Resources")
        for key in ["identifier", "nonRenewingSubscriptions", "products", "settings", "subscriptionGroups", "version"] {
            XCTAssertNotNil(file.root[key], "missing top-level key \(key)")
        }
        XCTAssertFalse((file.root["identifier"] as? String ?? "").isEmpty)
        XCTAssertNotNil(file.root["settings"] as? [String: Any])
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(file.versionMajor), 2, "the format with subscription groups")
    }

    func testThereIsExactlyOneSubscriptionGroupNamedFormlinePro() throws {
        let file = try StoreKitConfigurationFile.load()
        XCTAssertEqual(file.groups.count, 1)
        let group = try XCTUnwrap(file.groups.first)
        XCTAssertEqual(group.name, "Formline Pro")
        XCTAssertEqual(group.name, ProProduct.subscriptionGroupName)
        XCTAssertFalse(group.id.isEmpty)
        for subscription in group.subscriptions {
            XCTAssertEqual(subscription.groupID, group.id, subscription.productID)
            XCTAssertEqual(subscription.groupNumber, 1, "both plans are the same level of service")
        }
    }

    func testTheFileContainsExactlyTheTwoProductIdentifiers() throws {
        let file = try StoreKitConfigurationFile.load()
        XCTAssertEqual(file.allProductIDs.sorted(), ["app.formline.pro.annual", "app.formline.pro.monthly"])
        XCTAssertEqual(Set(file.allProductIDs), Set(ProProduct.allProductIDs))
        XCTAssertEqual(file.allProductIDs.count, 2, "no duplicates and nothing else")
        XCTAssertEqual((file.root["products"] as? [Any])?.count, 0, "no one-time purchases")
        XCTAssertEqual((file.root["nonRenewingSubscriptions"] as? [Any])?.count, 0)
        XCTAssertEqual(Set(file.subscriptions.map(\.internalID)).count, 2)
        for subscription in file.subscriptions {
            XCTAssertEqual(subscription.type, "RecurringSubscription", subscription.productID)
        }
    }

    /// "has no weekly recurring period"
    func testNoSubscriptionHasAWeeklyRecurringPeriod() throws {
        let file = try StoreKitConfigurationFile.load()
        XCTAssertFalse(file.subscriptions.isEmpty)
        for subscription in file.subscriptions {
            XCTAssertNotEqual(subscription.recurringPeriod, "P1W", subscription.productID)
            XCTAssertNotEqual(subscription.recurringPeriod, "P7D", subscription.productID)
            let period = try XCTUnwrap(StorePeriod(iso8601: subscription.recurringPeriod), subscription.recurringPeriod)
            XCTAssertFalse(period.isWeekly, subscription.productID)
            XCTAssertNotEqual(period.unit, .day, "no plan is billed in days or weeks: \(subscription.productID)")
            XCTAssertNotNil(SubscriptionPeriod(period), "\(subscription.productID) must be monthly or annual")
        }
        XCTAssertFalse(file.rawText.contains("\"recurringSubscriptionPeriod\" : \"P1W\""))
        XCTAssertNil(file.rawText.range(of: "weekly", options: .caseInsensitive), "nothing in the file is called weekly")
    }

    func testEachProductHasThePeriodItsIdentifierPromises() throws {
        let file = try StoreKitConfigurationFile.load()
        for subscription in file.subscriptions {
            let product = try XCTUnwrap(ProProduct(productID: subscription.productID))
            let period = try XCTUnwrap(StorePeriod(iso8601: subscription.recurringPeriod))
            XCTAssertEqual(SubscriptionPeriod(period), product.period, subscription.productID)
        }
        let periods = Dictionary(uniqueKeysWithValues: file.subscriptions.map { ($0.productID, $0.recurringPeriod) })
        XCTAssertEqual(periods, ["app.formline.pro.monthly": "P1M", "app.formline.pro.annual": "P1Y"])
    }

    /// "annual has a 7-day free trial"
    func testOnlyTheAnnualPlanHasAFreeTrialAndItLastsSevenDays() throws {
        let file = try StoreKitConfigurationFile.load()
        let monthly = try XCTUnwrap(file.subscriptions.first { $0.productID == ProProduct.monthly.productID })
        let annual = try XCTUnwrap(file.subscriptions.first { $0.productID == ProProduct.annual.productID })

        XCTAssertNil(monthly.introductoryOffer)

        let trial = try XCTUnwrap(annual.introductoryOffer)
        XCTAssertEqual(trial["paymentMode"] as? String, "free", "a free trial, not a reduced price")
        XCTAssertNil(trial["displayPrice"], "a free trial has no price")
        let length = try XCTUnwrap(StorePeriod(iso8601: try XCTUnwrap(trial["subscriptionPeriod"] as? String)))
        XCTAssertEqual(length, .sevenDays)
        XCTAssertEqual((trial["numberOfPeriods"] as? Int) ?? 1, 1)
    }

    /// Contract C7: "no discounts presented as time-limited".
    func testThereAreNoPromotionalCodeOrWinBackOffers() throws {
        let file = try StoreKitConfigurationFile.load()
        for subscription in file.subscriptions {
            XCTAssertEqual(subscription.discountOfferCount, 0, subscription.productID)
        }
    }

    func testProductNamesAndDescriptionsPassTheCopyRules() throws {
        let file = try StoreKitConfigurationFile.load()
        for subscription in file.subscriptions {
            let product = try XCTUnwrap(ProProduct(productID: subscription.productID))
            XCTAssertEqual(subscription.displayNames, [product.defaultDisplayName])
            for text in subscription.displayNames + subscription.descriptions {
                XCTAssertFalse(text.isEmpty)
                XCTAssertEqual(CopySafety.violations(in: text), [], text)
                XCTAssertEqual(PaywallCopyRules.violations(in: text), [], text)
            }
        }
    }

    /// The simulated offers (simulator, UI tests, previews) and the StoreKit file describe the same two plans.
    func testTheFileFedThroughTheOfferCatalogGivesTheSimulatedCatalog() throws {
        let file = try StoreKitConfigurationFile.load()
        let fromFile: [StoreProductDescription] = try file.subscriptions.map { subscription in
            var introductory: StoreIntroductoryOffer?
            if let offer = subscription.introductoryOffer {
                let mode: StoreIntroductoryOffer.PaymentMode = (offer["paymentMode"] as? String) == "free" ? .freeTrial : .unknown
                introductory = StoreIntroductoryOffer(
                    paymentMode: mode,
                    period: StorePeriod(iso8601: try XCTUnwrap(offer["subscriptionPeriod"] as? String)),
                    periodCount: (offer["numberOfPeriods"] as? Int) ?? 1
                )
            }
            return StoreProductDescription(
                productID: subscription.productID,
                displayName: subscription.displayNames.first ?? "",
                displayPrice: "€" + subscription.displayPrice,
                billingPeriod: StorePeriod(iso8601: subscription.recurringPeriod),
                introductoryOffer: introductory,
                isEligibleForIntroductoryOffer: true
            )
        }
        let offers = OfferCatalog.paywallOffers(from: fromFile)
        XCTAssertEqual(offers, SubscriptionOffer.simulatedCatalog)
        XCTAssertEqual(offers.map(\.period), [.monthly, .annual])

        let calendar = try TestTime.calendar()
        let now = try TestTime.date(2027, 1, 15, in: calendar)
        for offer in offers {
            let disclosure = PaywallDisclosure.make(offer: offer, now: now, calendar: calendar, locale: TestTime.britishEnglish)
            XCTAssertTrue(disclosure.isComplete, "\(offer.productID): \(disclosure.missingElements)")
        }
    }
}
