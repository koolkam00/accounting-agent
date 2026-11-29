import Foundation

/// Exactly what the paywall must show for one offer (spec §1, Guideline 3.1.2: "The paywall states price,
/// period, the trial end date, a restore button, and how to cancel"), plus the automatic-renewal statement.
///
/// Build it with `make(offer:now:calendar:locale:)` each time the paywall appears and again right before a
/// purchase starts (the trial end date depends on "now"). **Show a purchase button only while `isComplete` is
/// true**, show every string in `lines` in full and in the same text size as the price, and always show a button
/// titled `restoreButtonTitle`.
public struct PaywallDisclosure: Sendable, Equatable {
    /// The things a paywall must state.
    public enum Element: String, Sendable, CaseIterable, Hashable {
        /// The price, exactly as the store formats it.
        case price
        /// How often that price is charged.
        case period
        /// Required only for an offer with a free trial.
        case trialEndDate
        /// The statement that the subscription renews by itself until cancelled.
        case automaticRenewal
        /// Where and by when to cancel.
        case howToCancel
        /// The Restore purchases button.
        case restore
    }

    /// The offer these statements describe.
    public var offer: SubscriptionOffer
    /// "€39.99 per year"
    public var priceAndPeriod: String
    /// Trial length, the calendar date the trial ends and what is charged then. `nil` when there is no trial.
    public var trialTerms: String?
    /// The moment the trial ends, and the first charge is due, if it starts at `now`.
    public var trialEndDate: Date?
    /// `trialEndDate` as a calendar date in the runner's locale, e.g. "6 January 2027".
    public var trialEndDateText: String?
    /// "The subscription renews automatically every year at €39.99 until you cancel."
    public var automaticRenewal: String
    /// Where and by when to cancel.
    public var howToCancel: String
    /// Title of the Restore purchases button, which the paywall always shows.
    public var restoreButtonTitle: String
    /// "Start free trial" for an offer with a trial, otherwise "Subscribe".
    public var purchaseButtonTitle: String

    /// A disclosure from ready-made strings. Prefer `make(offer:now:calendar:locale:)`; whatever is passed here
    /// is still checked by `missingElements` and `isComplete`.
    public init(offer: SubscriptionOffer, priceAndPeriod: String, trialTerms: String?, trialEndDate: Date?, trialEndDateText: String?,
                automaticRenewal: String, howToCancel: String, restoreButtonTitle: String, purchaseButtonTitle: String) {
        self.offer = offer
        self.priceAndPeriod = priceAndPeriod
        self.trialTerms = trialTerms
        self.trialEndDate = trialEndDate
        self.trialEndDateText = trialEndDateText
        self.automaticRenewal = automaticRenewal
        self.howToCancel = howToCancel
        self.restoreButtonTitle = restoreButtonTitle
        self.purchaseButtonTitle = purchaseButtonTitle
    }

    /// The disclosure for `offer` if the runner subscribed at `now`.
    ///
    /// The trial's end is the moment the App Store will first charge: the trial length counted the store's way
    /// (`StorePeriod.date(after:calendar:)` — a 7-day trial is exactly 168 hours). That moment is then written as
    /// a calendar date for the runner.
    /// - Parameters:
    ///   - calendar: the runner's calendar. Its time zone decides which calendar day that moment falls on (it
    ///     matters near midnight), and the date is written in this calendar. Pass `Calendar.current` in the app.
    ///   - locale: formats the trial end date. The sentences themselves are English.
    public static func make(offer: SubscriptionOffer, now: Date, calendar: Calendar, locale: Locale) -> PaywallDisclosure {
        let priceAndPeriod = PaywallCopy.priceAndPeriod(displayPrice: offer.displayPrice, period: offer.period)
        var trialTerms: String?
        var trialEndDate: Date?
        var trialEndDateText: String?
        if let trial = offer.trial, let endDate = trial.endDate(startingAt: now, calendar: calendar) {
            let text = dateText(endDate, calendar: calendar, locale: locale)
            trialEndDate = endDate
            trialEndDateText = text
            trialTerms = PaywallCopy.trialTerms(duration: trial.duration, endDateText: text, priceAndPeriod: priceAndPeriod)
        }
        return PaywallDisclosure(
            offer: offer,
            priceAndPeriod: priceAndPeriod,
            trialTerms: trialTerms,
            trialEndDate: trialEndDate,
            trialEndDateText: trialEndDateText,
            automaticRenewal: PaywallCopy.automaticRenewal(displayPrice: offer.displayPrice, period: offer.period),
            howToCancel: PaywallCopy.howToCancel,
            restoreButtonTitle: PaywallCopy.restoreButtonTitle,
            purchaseButtonTitle: offer.trial == nil ? PaywallCopy.subscribeButtonTitle : PaywallCopy.startTrialButtonTitle
        )
    }

    /// The statements to show next to the purchase button, in order: price and period, trial terms (when the
    /// offer has a trial), automatic renewal, how to cancel.
    public var lines: [String] {
        var result = [priceAndPeriod]
        if offer.trial != nil, let trialTerms { result.append(trialTerms) }
        result.append(automaticRenewal)
        result.append(howToCancel)
        return result.filter { !Self.isBlank($0) }
    }

    /// `lines` plus both button titles: every string this disclosure puts on screen.
    public var allCopy: [String] {
        (lines + [purchaseButtonTitle, restoreButtonTitle]).filter { !Self.isBlank($0) }
    }

    /// The required elements this disclosure does NOT state. Empty when the paywall may sell the offer.
    public var missingElements: [Element] {
        var missing: [Element] = []
        let price = offer.displayPrice.trimmingCharacters(in: .whitespacesAndNewlines)
        if price.isEmpty || !priceAndPeriod.contains(price) { missing.append(.price) }
        if !priceAndPeriod.contains(offer.period.perPeriodPhrase) { missing.append(.period) }
        if offer.trial != nil {
            let dateText = trialEndDateText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if trialEndDate == nil || dateText.isEmpty || !(trialTerms ?? "").contains(dateText) { missing.append(.trialEndDate) }
        }
        if !Self.mentions(automaticRenewal, "renew") { missing.append(.automaticRenewal) }
        if !Self.mentions(howToCancel, "cancel") || !Self.mentions(howToCancel, "settings") { missing.append(.howToCancel) }
        if !Self.mentions(restoreButtonTitle, "restore") { missing.append(.restore) }
        return missing
    }

    /// False if any required element is missing. An incomplete disclosure must not be shown with a purchase button.
    public var isComplete: Bool { missingElements.isEmpty }

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func mentions(_ text: String, _ word: String) -> Bool {
        text.lowercased().contains(word)
    }

    /// A calendar date with no time of day, long style: "6 January 2027" (en_GB), "January 6, 2027" (en_US).
    static func dateText(_ date: Date, calendar: Calendar, locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateStyle = .long
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }
}
