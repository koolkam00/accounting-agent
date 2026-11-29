import Core
import XCTest
@testable import Entitlements

/// Spec §1: "No countdown timers, fake discounts, or weekly plans." Task rule: "No countdowns, no "% off", no
/// "limited time", no "only today"". Plus Core's copy rules (no medical claims) for every string.
final class PaywallCopyRulesTests: XCTestCase {
    // MARK: Each banned tactic is caught

    private func assertFlags(_ text: String, as label: String, file: StaticString = #filePath, line: UInt = #line) {
        let found = PaywallCopyRules.violations(in: text)
        XCTAssertTrue(found.contains(label), "\"\(text)\" should be flagged as \(label), got \(found)", file: file, line: line)
        XCTAssertFalse(PaywallCopyRules.isClean(text), file: file, line: line)
    }

    func testCountdownsAreFlagged() {
        assertFlags("Countdown to the end of the offer", as: "countdown")
        assertFlags("count-down", as: "countdown")
        assertFlags("Offer timer", as: "countdown")
        assertFlags("09:59", as: "countdown")
        assertFlags("Offer closes in 23:59:59", as: "countdown")
        assertFlags("Only 3 hours left", as: "time left")
        assertFlags("2 days remaining", as: "time left")
        assertFlags("15 minutes to go", as: "time left")
        assertFlags("Time is running out", as: "time left")
        assertFlags("Offer ends soon", as: "ends soon")
        assertFlags("Expires today", as: "ends soon")
        assertFlags("Ending in 3 days", as: "ends soon")
        assertFlags("Ends tonight", as: "ends soon")
    }

    func testPercentOffIsFlagged() {
        assertFlags("50% off", as: "percent off")
        assertFlags("50 % OFF your first year", as: "percent off")
        assertFlags("20% discount", as: "percent off")
        assertFlags("30 percent off", as: "percent off")
        assertFlags("Save 40% with the annual plan", as: "percent off")
        assertFlags("Save €32 a year", as: "percent off")
        assertFlags("Saving up to $20", as: "percent off")
    }

    func testDiscountFramingIsFlagged() {
        assertFlags("Discounted annual plan", as: "discount")
        assertFlags("Summer sale", as: "discount")
        assertFlags("Best deal", as: "discount")
        assertFlags("Half price for a year", as: "discount")
        assertFlags("Special offer", as: "discount")
        assertFlags("A special price for you", as: "discount")
    }

    func testLimitedTimeIsFlagged() {
        assertFlags("Limited time", as: "limited time")
        assertFlags("LIMITED-TIME price", as: "limited time")
        assertFlags("Limited offer", as: "limited time")
        assertFlags("For a limited period", as: "limited time")
        assertFlags("While stocks last", as: "limited time")
    }

    func testOnlyTodayIsFlagged() {
        assertFlags("Only today", as: "only today")
        assertFlags("Today only: Pro for less", as: "only today")
        assertFlags("Tonight only", as: "only today")
        assertFlags("This week only", as: "only today")
        assertFlags("Last chance to join", as: "only today")
        assertFlags("One-time offer", as: "only today")
        assertFlags("Act now", as: "only today")
        assertFlags("Hurry", as: "only today")
        assertFlags("Don't miss out", as: "only today")
        assertFlags("Don’t miss out", as: "only today")
    }

    func testWeeklyPricingIsFlagged() {
        assertFlags("Weekly plan", as: "weekly price")
        assertFlags("€0.77 per week", as: "weekly price")
        assertFlags("Less than €1 a week", as: "weekly price")
        assertFlags("€0.99/week", as: "weekly price")
        assertFlags("Billed every week", as: "weekly price")
    }

    func testEveryRuleHasAWorkingPattern() {
        XCTAssertEqual(
            PaywallCopyRules.bannedPatterns.map(\.label),
            ["countdown", "time left", "ends soon", "percent off", "discount", "limited time", "only today", "weekly price"]
        )
        for entry in PaywallCopyRules.bannedPatterns {
            XCTAssertNoThrow(try NSRegularExpression(pattern: entry.pattern, options: [.caseInsensitive]), entry.label)
        }
    }

    // MARK: Honest wording is not caught

    func testPlainTermsAreNotFlagged() {
        let honest = [
            "€39.99 per year",
            "€5.99 per month",
            "Free for 7 days. If you start today, the free trial ends on 6 January 2027.",
            "You then pay €39.99 per year unless you cancel at least 24 hours before the trial ends.",
            "The subscription renews automatically every year at €39.99 until you cancel.",
            "Cancel any time in Settings › Apple Account › Subscriptions, at least 24 hours before renewal.",
            "Your trial ends on January 6, 2027.",
            "Save everything Formline holds about you to a file.",
            "Restore purchases",
        ]
        for text in honest {
            XCTAssertEqual(PaywallCopyRules.violations(in: text), [], text)
        }
    }

    // MARK: All copy this package can put on screen

    /// Every user-facing string in the package: fixed copy, feature names and summaries, product names, and the
    /// disclosure for each simulated offer on several dates and in several locales.
    private func allPaywallCopy() throws -> [String] {
        var copy = PaywallCopy.allStaticCopy
        copy += AppFeature.allCases.flatMap { [$0.displayName, $0.summary] }
        copy += ProProduct.allCases.map(\.defaultDisplayName)
        copy.append(ProProduct.subscriptionGroupName)
        copy += SubscriptionOffer.simulatedCatalog.flatMap { [$0.displayName, $0.displayPrice] }

        let calendar = try TestTime.calendar()
        let locales = ["en_GB", "en_US", "en_IE", "de_DE", "fr_FR", "es_ES", "it_IT", "nl_NL", "sv_SE", "ja_JP"].map(Locale.init(identifier:))
        var day = try TestTime.date(2026, 12, 1, in: calendar)
        for _ in 0..<70 {
            for offer in SubscriptionOffer.simulatedCatalog {
                for locale in locales {
                    copy += PaywallDisclosure.make(offer: offer, now: day, calendar: calendar, locale: locale).allCopy
                }
            }
            day = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: day))
        }
        // Other trial lengths and periods the store could report.
        for duration in [StorePeriod.days(3), .days(1), .weeks(2), .months(1), .months(3), .years(1)] {
            let offer = SubscriptionOffer(productID: ProProduct.annual.productID, displayName: "Formline Pro Annual", displayPrice: "$39.99",
                                          period: .annual, trial: TrialTerms(duration: try XCTUnwrap(duration)))
            copy += PaywallDisclosure.make(offer: offer, now: day, calendar: calendar, locale: TestTime.britishEnglish).allCopy
        }
        return Array(Set(copy)).sorted()
    }

    func testAllPaywallCopyPassesThePaywallCopyRules() throws {
        let copy = try allPaywallCopy()
        XCTAssertGreaterThan(copy.count, 100)
        for text in copy {
            XCTAssertEqual(PaywallCopyRules.violations(in: text), [], text)
        }
    }

    /// Contract A.11: "Lint your copy in a unit test with `CopySafety.violations(in:)` from Core."
    func testAllPaywallCopyPassesCoreCopySafety() throws {
        for text in try allPaywallCopy() {
            XCTAssertEqual(CopySafety.violations(in: text), [], text)
        }
    }

    func testNoCopyIsBlankOrShouting() throws {
        for text in try allPaywallCopy() {
            XCTAssertFalse(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            XCTAssertFalse(text.contains("!"), "no exclamation marks on a paywall: \(text)")
        }
    }

    func testFeatureNamesAreUniqueAndSummariesAreSentences() {
        XCTAssertEqual(Set(AppFeature.allCases.map(\.displayName)).count, AppFeature.allCases.count)
        for feature in AppFeature.allCases {
            XCTAssertTrue(feature.summary.hasSuffix("."), "\(feature)")
            XCTAssertFalse(feature.displayName.hasSuffix("."), "\(feature)")
        }
    }
}
