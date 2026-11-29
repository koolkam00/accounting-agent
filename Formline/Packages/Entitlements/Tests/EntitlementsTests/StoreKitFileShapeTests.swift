import Foundation
import XCTest
@testable import Entitlements

/// Contract C5: "no weekly plan in the StoreKit file". Contract C7: "monthly and annual auto-renewing
/// subscriptions in one group, optional 7-day free trial on annual. No weekly plan, no lifetime countdowns".
///
/// `StoreKitConfigurationFileTests` reads the file through a typed reader. These tests go two other ways: they
/// scan the raw text with regular expressions (no JSON model that could hide a key), and they compare the file's
/// shape with a StoreKit configuration file that Xcode really wrote in the same format version (4.0; the key
/// lists below were taken from one in a public repository on 2026-11-29).
final class StoreKitFileShapeTests: XCTestCase {
    private func rawText() throws -> String {
        guard let root = ReviewPaths.formlineRoot() else {
            throw XCTSkip("Formline.storekit not found: the package was moved out of the repository")
        }
        return try String(contentsOf: root.appendingPathComponent("Resources/Formline.storekit"), encoding: .utf8)
    }

    private func json() throws -> [String: Any] {
        try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(try rawText().utf8)) as? [String: Any])
    }

    /// Every string value written for `key` anywhere in the raw text, in file order.
    private func values(of key: String, in text: String) throws -> [String] {
        let regex = try NSRegularExpression(pattern: "\"\(NSRegularExpression.escapedPattern(for: key))\"\\s*:\\s*\"([^\"]*)\"")
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            Range(match.range(at: 1), in: text).map { String(text[$0]) }
        }
    }

    // MARK: Raw text

    /// "No weekly plan": every recurring period written anywhere in the file is one month or one year.
    func testEveryRecurringPeriodInTheRawTextIsOneMonthOrOneYear() throws {
        let text = try rawText()
        let periods = try values(of: "recurringSubscriptionPeriod", in: text)
        XCTAssertEqual(periods.sorted(), ["P1M", "P1Y"])
        for banned in ["P1W", "P2W", "P7D", "P3D", "P14D", "P1D"] {
            XCTAssertFalse(periods.contains(banned), "a plan billed every \(banned)")
        }
        // The only week in the file is the length of the free trial, and it appears exactly once.
        XCTAssertEqual(try values(of: "subscriptionPeriod", in: text), ["P1W"])
        XCTAssertEqual(text.components(separatedBy: "P1W").count - 1, 1)
        XCTAssertEqual(text.components(separatedBy: "\"paymentMode\"").count - 1, 1)
        XCTAssertEqual(try values(of: "paymentMode", in: text), ["free"])
    }

    func testTheRawTextNamesExactlyTheTwoProductsAndNothingLifetimeOrConsumable() throws {
        let text = try rawText()
        XCTAssertEqual(try values(of: "productID", in: text).sorted(), ProProduct.allProductIDs.sorted())
        XCTAssertEqual(try values(of: "type", in: text), ["RecurringSubscription", "RecurringSubscription"])
        for word in ["NonConsumable", "Consumable", "\"NonRenewingSubscription\"", "lifetime", "weekly", "week", "discount", "offerID"] {
            XCTAssertNil(text.range(of: word, options: .caseInsensitive), "\"\(word)\" appears in the StoreKit file")
        }
        XCTAssertEqual(try values(of: "name", in: text).filter { $0 == ProProduct.subscriptionGroupName }.count, 1)
        // Both plans point at the one group.
        let groupIDs = try values(of: "subscriptionGroupID", in: text)
        XCTAssertEqual(groupIDs.count, 2)
        XCTAssertEqual(Set(groupIDs).count, 1)
        XCTAssertEqual(try values(of: "id", in: text), [try XCTUnwrap(groupIDs.first)])
    }

    /// Prices are plain decimal numbers (the storefront adds the currency), and a year costs less than twelve
    /// months, so the annual plan is never the dearer way to subscribe.
    func testPricesArePlainNumbersAndAnnualIsNotDearerThanTwelveMonths() throws {
        let text = try rawText()
        let prices = try values(of: "displayPrice", in: text)
        XCTAssertEqual(prices.count, 2)
        var byProduct: [String: Decimal] = [:]
        let subscriptions = try XCTUnwrap(((try json()["subscriptionGroups"] as? [[String: Any]])?.first?["subscriptions"]) as? [[String: Any]])
        for subscription in subscriptions {
            let price = try XCTUnwrap(subscription["displayPrice"] as? String)
            XCTAssertNotNil(price.range(of: #"^\d+\.\d{2}$"#, options: .regularExpression), price)
            byProduct[try XCTUnwrap(subscription["productID"] as? String)] = try XCTUnwrap(Decimal(string: price, locale: Locale(identifier: "en_US_POSIX")))
        }
        let monthly = try XCTUnwrap(byProduct[ProProduct.monthly.productID])
        let annual = try XCTUnwrap(byProduct[ProProduct.annual.productID])
        XCTAssertGreaterThan(monthly, 0)
        XCTAssertGreaterThan(annual, monthly)
        XCTAssertLessThan(annual, monthly * 12)
        // The simulated offers quote the same numbers.
        XCTAssertTrue(SubscriptionOffer.simulatedMonthly.displayPrice.hasSuffix("\(monthly)"))
        XCTAssertTrue(SubscriptionOffer.simulatedAnnual.displayPrice.hasSuffix("\(annual)"))
    }

    // MARK: Shape of a real format-4.0 file

    func testTheFileHasTheShapeXcodeWritesForFormatVersionFour() throws {
        let root = try json()
        XCTAssertEqual(Set(root.keys), ["appPolicies", "identifier", "nonRenewingSubscriptions", "products", "settings",
                                        "subscriptionGroups", "version"])
        let version = try XCTUnwrap(root["version"] as? [String: Any])
        guard version["major"] as? Int == 4, version["minor"] as? Int == 0 else {
            // Xcode rewrites the file in its own newest format when someone saves it there. The key lists below
            // are the format-4.0 ones; they have to be derived again from a real file of the new format.
            throw XCTSkip("Formline.storekit is no longer format 4.0 (\(version)); update the expected shape")
        }

        let settings = try XCTUnwrap(root["settings"] as? [String: Any])
        XCTAssertTrue(Set(settings.keys).isSuperset(of: ["_failTransactionsEnabled", "_locale", "_storefront", "_storeKitErrors"]))
        XCTAssertEqual(settings["_failTransactionsEnabled"] as? Bool, false, "purchases must not be set to fail")
        XCTAssertEqual(settings["_storefront"] as? String, "USA")
        XCTAssertEqual(settings["_locale"] as? String, "en_US")
        let errors = try XCTUnwrap(settings["_storeKitErrors"] as? [[String: Any]])
        XCTAssertEqual(errors.compactMap { $0["name"] as? String }, [
            "Load Products", "Purchase", "Verification", "App Store Sync", "Subscription Status", "App Transaction",
            "Manage Subscriptions Sheet", "Refund Request Sheet", "Offer Code Redeem Sheet",
        ])
        for error in errors {
            XCTAssertEqual(error["enabled"] as? Bool, false, "no simulated store error is left switched on")
            XCTAssertTrue(error["current"] is NSNull)
        }

        let policies = try XCTUnwrap(root["appPolicies"] as? [String: Any])
        XCTAssertEqual(Set(policies.keys), ["eula", "policies"])

        let groups = try XCTUnwrap(root["subscriptionGroups"] as? [[String: Any]])
        XCTAssertEqual(groups.count, 1)
        let group = try XCTUnwrap(groups.first)
        XCTAssertEqual(Set(group.keys), ["id", "localizations", "name", "subscriptions"])
        let subscriptionKeys: Set<String> = [
            "adHocOffers", "codeOffers", "displayPrice", "familyShareable", "groupNumber", "internalID", "introductoryOffer",
            "localizations", "productID", "recurringSubscriptionPeriod", "referenceName", "subscriptionGroupID", "type",
            "winbackOffers",
        ]
        let subscriptions = try XCTUnwrap(group["subscriptions"] as? [[String: Any]])
        XCTAssertEqual(subscriptions.count, 2)
        for subscription in subscriptions {
            XCTAssertEqual(Set(subscription.keys), subscriptionKeys, "\(subscription["productID"] ?? "?")")
            XCTAssertEqual(subscription["familyShareable"] as? Bool, false)
            for offers in ["adHocOffers", "codeOffers", "winbackOffers"] {
                XCTAssertEqual((subscription[offers] as? [Any])?.count, 0, offers)
            }
            let localizations = try XCTUnwrap(subscription["localizations"] as? [[String: Any]])
            XCTAssertEqual(localizations.count, 1)
            XCTAssertEqual(Set(try XCTUnwrap(localizations.first).keys), ["description", "displayName", "locale"])
        }
        // A free trial is written with exactly these keys in format 4; a plan without one is written as null.
        let introductory = subscriptions.map { $0["introductoryOffer"] }
        XCTAssertEqual(introductory.filter { $0 is NSNull }.count, 1)
        let trial = try XCTUnwrap(introductory.compactMap { $0 as? [String: Any] }.first)
        XCTAssertEqual(Set(trial.keys), ["internalID", "paymentMode", "subscriptionPeriod"])
    }

    func testIdentifiersAreDistinctEightDigitHexStringsAsXcodeGeneratesThem() throws {
        let text = try rawText()
        let identifiers = try values(of: "identifier", in: text) + (try values(of: "id", in: text)) + (try values(of: "internalID", in: text))
        XCTAssertEqual(identifiers.count, 5, "the file, the group, two plans and the trial")
        XCTAssertEqual(Set(identifiers).count, identifiers.count)
        for identifier in identifiers {
            XCTAssertNotNil(identifier.range(of: "^[0-9A-F]{8}$", options: .regularExpression), identifier)
        }
    }

    /// The scheme that runs the app must use THIS file, or local purchases would be tested against something
    /// these tests never looked at. Skipped when the project manifest is not next to the package.
    func testTheXcodeSchemeUsesThisStoreKitFile() throws {
        guard let root = ReviewPaths.formlineRoot() else { throw XCTSkip("not inside the repository") }
        let manifest = root.appendingPathComponent("project.yml")
        guard let text = try? String(contentsOf: manifest, encoding: .utf8) else { throw XCTSkip("no project.yml") }
        let regex = try NSRegularExpression(pattern: #"storeKitConfiguration:\s*(\S+)"#)
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text))
        let paths = matches.compactMap { Range($0.range(at: 1), in: text).map { String(text[$0]) } }
        XCTAssertEqual(paths, ["Resources/Formline.storekit"])
    }
}
