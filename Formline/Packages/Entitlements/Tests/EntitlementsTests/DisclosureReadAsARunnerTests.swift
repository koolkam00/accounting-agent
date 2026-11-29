import XCTest
@testable import Entitlements

/// Spec §1, Guideline 3.1.2: "The paywall states price, period, the trial end date, a restore button, and how to
/// cancel." Contract C5: "paywall disclosure complete".
///
/// `PaywallDisclosureTests` compares the disclosure with expected strings and trusts `isComplete`. These tests
/// read the text the way a runner (or an App Review reader) would — one block of prose — and they attack
/// `isComplete` by damaging one statement at a time.
final class DisclosureReadAsARunnerTests: XCTestCase {
    private let locales = ["en_GB", "en_US", "en_AU", "de_DE", "fr_FR", "es_ES", "it_IT", "nl_NL", "pt_BR", "sv_SE", "ja_JP"]
        .map(Locale.init(identifier:))

    private func calendar(offsetHours: Int) throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: offsetHours * 3_600))
        return calendar
    }

    /// Everything on screen next to the purchase button, as one text.
    private func screenText(_ disclosure: PaywallDisclosure) -> String {
        disclosure.lines.joined(separator: "\n")
    }

    // MARK: Reading the text

    func testEveryRequiredStatementCanBeReadOffTheScreenForBothPlans() throws {
        let starts = [
            CivilDate.utcDate(year: 2026, month: 12, day: 28, hour: 7),
            CivilDate.utcDate(year: 2027, month: 2, day: 24, hour: 22, minute: 15),
            CivilDate.utcDate(year: 2028, month: 2, day: 23, hour: 12),
            CivilDate.utcDate(year: 2027, month: 7, day: 31, hour: 23, minute: 59),
        ]
        var disclosuresRead = 0
        for offer in SubscriptionOffer.simulatedCatalog {
            for locale in locales {
                for offsetHours in [-8, 0, 2, 9] {
                    let calendar = try calendar(offsetHours: offsetHours)
                    for now in starts {
                        let disclosure = PaywallDisclosure.make(offer: offer, now: now, calendar: calendar, locale: locale)
                        let text = screenText(disclosure)
                        let context = "\(offer.productID) \(locale.identifier) UTC\(offsetHours)"

                        // Price and period, in one statement, with the store's own price string.
                        XCTAssertTrue(text.contains("\(offer.displayPrice) \(offer.period == .annual ? "per year" : "per month")"), context)
                        XCTAssertFalse(text.contains(offer.period == .annual ? "per month" : "per year"), "only this plan's period: \(context)")
                        // Automatic renewal and how to cancel.
                        XCTAssertTrue(text.contains("renews automatically"), context)
                        XCTAssertTrue(text.contains("until you cancel"), context)
                        XCTAssertTrue(text.contains("Settings › Apple Account › Subscriptions"), context)
                        XCTAssertTrue(text.contains("at least 24 hours before"), context)
                        // The restore button.
                        XCTAssertEqual(disclosure.restoreButtonTitle, "Restore purchases")
                        XCTAssertTrue(disclosure.allCopy.contains("Restore purchases"))

                        if offer.trial != nil {
                            // The trial end date: a calendar date, the one seven 24-hour days from now, in the
                            // runner's own time zone and locale.
                            let end = now.addingTimeInterval(7 * 86_400)
                            let local = CivilDate.utcParts(end.addingTimeInterval(TimeInterval(offsetHours * 3_600)))
                            let formatter = DateFormatter()
                            formatter.locale = locale
                            formatter.calendar = calendar
                            formatter.timeZone = calendar.timeZone
                            formatter.dateStyle = .long
                            formatter.timeStyle = .none
                            let dateText = try XCTUnwrap(disclosure.trialEndDateText)
                            let readBack = try XCTUnwrap(formatter.date(from: dateText), "\"\(dateText)\" is not a date in \(locale.identifier)")
                            let readParts = CivilDate.utcParts(readBack.addingTimeInterval(TimeInterval(offsetHours * 3_600)))
                            XCTAssertEqual(Array(readParts.prefix(3)), Array(local.prefix(3)), context)
                            XCTAssertTrue(text.contains("the free trial ends on \(dateText)"), context)
                            XCTAssertTrue(text.contains("Free for 7 days"), context)
                            XCTAssertEqual(disclosure.purchaseButtonTitle, "Start free trial")
                        } else {
                            XCTAssertFalse(text.localizedCaseInsensitiveContains("trial"), context)
                            XCTAssertEqual(disclosure.purchaseButtonTitle, "Subscribe")
                        }
                        XCTAssertTrue(disclosure.isComplete, context)
                        XCTAssertEqual(Set(disclosure.lines).count, disclosure.lines.count, "no statement twice")
                        disclosuresRead += 1
                    }
                }
            }
        }
        XCTAssertEqual(disclosuresRead, 2 * locales.count * 4 * starts.count)
    }

    // MARK: Damaging the text

    private typealias Damage = (name: String, apply: (inout PaywallDisclosure) -> Void, expected: PaywallDisclosure.Element)

    /// One way to remove or falsify each required statement.
    private var damages: [Damage] {
        [
            ("price removed", { $0.priceAndPeriod = $0.priceAndPeriod.replacingOccurrences(of: $0.offer.displayPrice, with: "") }, .price),
            ("price changed", { $0.priceAndPeriod = "€0.99 " + $0.offer.period.perPeriodPhrase }, .price),
            ("period removed", { $0.priceAndPeriod = $0.offer.displayPrice }, .period),
            ("renewal blank", { $0.automaticRenewal = "   " }, .automaticRenewal),
            ("renewal off-topic", { $0.automaticRenewal = "Thank you for supporting Formline." }, .automaticRenewal),
            ("cancel blank", { $0.howToCancel = "\n" }, .howToCancel),
            ("cancel without the place", { $0.howToCancel = "You can cancel whenever you like." }, .howToCancel),
            ("cancel without the word", { $0.howToCancel = "Open Settings › Apple Account › Subscriptions." }, .howToCancel),
            ("restore blank", { $0.restoreButtonTitle = "" }, .restore),
            ("restore renamed", { $0.restoreButtonTitle = "Already subscribed?" }, .restore),
        ]
    }

    private var trialDamages: [Damage] {
        [
            ("trial line removed", { $0.trialTerms = nil }, .trialEndDate),
            ("trial line blank", { $0.trialTerms = "  " }, .trialEndDate),
            ("trial date removed", { $0.trialEndDate = nil }, .trialEndDate),
            ("trial date text removed", { $0.trialEndDateText = nil }, .trialEndDate),
            ("trial date text blank", { $0.trialEndDateText = " " }, .trialEndDate),
            ("trial line with a duration but no date", { $0.trialTerms = "Free for 7 days, then the full price." }, .trialEndDate),
            ("trial line with another date", { $0.trialTerms = "The free trial ends on 1 January 2000." }, .trialEndDate),
        ]
    }

    /// "isComplete == false when any required element is missing": every single damage is caught, names the
    /// right element, and no damage is masked by another one.
    func testEverySingleDamageMakesTheDisclosureIncomplete() throws {
        let calendar = try calendar(offsetHours: 1)
        let now = CivilDate.utcDate(year: 2027, month: 5, day: 30, hour: 20)
        for offer in SubscriptionOffer.simulatedCatalog {
            let intact = PaywallDisclosure.make(offer: offer, now: now, calendar: calendar, locale: Locale(identifier: "en_GB"))
            XCTAssertTrue(intact.isComplete)
            let applicable = damages + (offer.trial == nil ? [] : trialDamages)
            for damage in applicable {
                var damaged = intact
                damage.apply(&damaged)
                XCTAssertNotEqual(damaged, intact, damage.name)
                XCTAssertFalse(damaged.isComplete, "\(offer.productID): \(damage.name)")
                XCTAssertTrue(damaged.missingElements.contains(damage.expected), "\(offer.productID): \(damage.name) → \(damaged.missingElements)")
            }
            // Two damages at once never cancel each other out.
            for first in applicable {
                for second in applicable {
                    var damaged = intact
                    first.apply(&damaged)
                    second.apply(&damaged)
                    XCTAssertFalse(damaged.isComplete, "\(first.name) + \(second.name)")
                }
            }
        }
    }

    /// Every element of the checklist is reachable by some damage, so none of them is decoration.
    func testEveryChecklistElementIsExercised() {
        let exercised = Set((damages + trialDamages).map(\.expected))
        XCTAssertEqual(exercised, Set(PaywallDisclosure.Element.allCases))
    }

    /// A disclosure assembled by hand (not by `make`) gets no free pass.
    func testAHandMadeDisclosureIsHeldToTheSameChecklist() {
        let offer = SubscriptionOffer.simulatedAnnual
        let empty = PaywallDisclosure(offer: offer, priceAndPeriod: "", trialTerms: nil, trialEndDate: nil, trialEndDateText: nil,
                                      automaticRenewal: "", howToCancel: "", restoreButtonTitle: "", purchaseButtonTitle: "Buy")
        XCTAssertEqual(Set(empty.missingElements), Set(PaywallDisclosure.Element.allCases))
        XCTAssertEqual(empty.lines, [])
        XCTAssertEqual(empty.allCopy, ["Buy"])
        XCTAssertFalse(empty.isComplete)
    }
}
