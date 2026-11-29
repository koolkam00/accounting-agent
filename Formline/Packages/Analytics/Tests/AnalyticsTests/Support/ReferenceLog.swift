import Analytics
import Core

/// The log's written form, worked out a second time from its documentation: by hand-typed names, by a calendar
/// made of integer arithmetic, and by plain string building. Nothing here calls the package's coding or
/// Foundation's date formatting, so agreement between the two is evidence and not an echo.
enum ReferenceLog {
    /// The 18 stable names, typed out again.
    static let names: [String] = [
        "app_opened", "onboarding_completed", "capture_started", "capture_gate_blocked", "capture_completed",
        "capture_abandoned", "analysis_completed", "analysis_refused", "result_viewed", "metric_detail_opened",
        "compare_viewed", "drift_viewed", "drill_opened", "share_card_created", "paywall_shown",
        "purchase_completed", "export_requested", "delete_all_completed",
    ]

    /// Every key of the event's flat form with its value as a JSON literal (a quoted token, `true` or `false`).
    static func fields(_ event: AnalyticsEvent) -> [String: String] {
        switch event {
        case .appOpened: return ["name": quoted("app_opened")]
        case .onboardingCompleted: return ["name": quoted("onboarding_completed")]
        case let .captureStarted(view, environment):
            return ["name": quoted("capture_started"), "view": quoted(view.rawValue), "environment": quoted(environment.rawValue)]
        case .captureGateBlocked: return ["name": quoted("capture_gate_blocked")]
        case .captureCompleted: return ["name": quoted("capture_completed")]
        case .captureAbandoned: return ["name": quoted("capture_abandoned")]
        case let .analysisCompleted(bucket):
            return ["name": quoted("analysis_completed"), "durationBucket": quoted(token(bucket))]
        case let .analysisRefused(reason): return ["name": quoted("analysis_refused"), "reason": quoted(reason.rawValue)]
        case let .resultViewed(detailed): return ["name": quoted("result_viewed"), "detailed": detailed ? "true" : "false"]
        case let .metricDetailOpened(metric): return ["name": quoted("metric_detail_opened"), "metric": quoted(metric.rawValue)]
        case let .compareViewed(comparable): return ["name": quoted("compare_viewed"), "comparable": comparable ? "true" : "false"]
        case .driftViewed: return ["name": quoted("drift_viewed")]
        case .drillOpened: return ["name": quoted("drill_opened")]
        case .shareCardCreated: return ["name": quoted("share_card_created")]
        case let .paywallShown(trigger): return ["name": quoted("paywall_shown"), "trigger": quoted(trigger.rawValue)]
        case .purchaseCompleted: return ["name": quoted("purchase_completed")]
        case .exportRequested: return ["name": quoted("export_requested")]
        case .deleteAllCompleted: return ["name": quoted("delete_all_completed")]
        }
    }

    /// The log line for an event noted at a whole second: keys in alphabetical order, no spaces, no newline.
    static func line(_ event: AnalyticsEvent, at secondsSince1970: Int) -> String {
        var all = fields(event)
        all["at"] = quoted(timestamp(secondsSince1970))
        let body = all.keys.sorted().map { key in "\"\(key)\":\(all[key] ?? "null")" }.joined(separator: ",")
        return "{\(body)}"
    }

    /// `yyyy-MM-ddTHH:mm:ssZ` for a count of seconds since 1970 in UTC, by integer arithmetic alone
    /// (days to civil date in the proleptic Gregorian calendar; valid for years 1 to 9999).
    static func timestamp(_ secondsSince1970: Int) -> String {
        var days = secondsSince1970 / 86_400
        var secondOfDay = secondsSince1970 % 86_400
        if secondOfDay < 0 {
            secondOfDay += 86_400
            days -= 1
        }
        let shifted: Int = days + 719_468                  // days since 0000-03-01
        let era: Int = (shifted >= 0 ? shifted : shifted - 146_096) / 146_097
        let dayOfEra: Int = shifted - era * 146_097
        let leapCorrection: Int = dayOfEra / 1_460 - dayOfEra / 36_524 + dayOfEra / 146_096
        let yearOfEra: Int = (dayOfEra - leapCorrection) / 365
        let daysBeforeYear: Int = 365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100
        let dayOfYear: Int = dayOfEra - daysBeforeYear     // 0 = 1 March
        let monthFromMarch: Int = (5 * dayOfYear + 2) / 153
        let day: Int = dayOfYear - (153 * monthFromMarch + 2) / 5 + 1
        let month: Int = monthFromMarch < 10 ? monthFromMarch + 3 : monthFromMarch - 9
        let year: Int = yearOfEra + era * 400 + (month <= 2 ? 1 : 0)
        let hour: Int = secondOfDay / 3_600
        let minute: Int = secondOfDay % 3_600 / 60
        let second: Int = secondOfDay % 60
        let date: String = [padded(year, 4), padded(month, 2), padded(day, 2)].joined(separator: "-")
        let time: String = [padded(hour, 2), padded(minute, 2), padded(second, 2)].joined(separator: ":")
        return date + "T" + time + "Z"
    }

    private static func token(_ bucket: AnalysisDurationBucket) -> String {
        switch bucket {
        case .under5Seconds: "under5s"
        case .from5To15Seconds: "5to15s"
        case .from15To30Seconds: "15to30s"
        case .from30To60Seconds: "30to60s"
        case .from60To120Seconds: "60to120s"
        case .from120Seconds: "120sOrMore"
        }
    }

    private static func quoted(_ text: String) -> String {
        "\"\(text)\""
    }

    private static func padded(_ value: Int, _ width: Int) -> String {
        let digits = String(value)
        return String(repeating: "0", count: max(0, width - digits.count)) + digits
    }
}
