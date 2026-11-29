import Analytics
import Core
import Foundation

enum Fixture {
    /// 2026-11-29T14:02:11Z.
    static let instant = Date(timeIntervalSince1970: 1_795_960_931)
    static let instantText = "2026-11-29T14:02:11Z"

    static func clock() -> ManualDateProvider {
        ManualDateProvider(instant)
    }

    /// A varied, repeating stream of events; `event(n)` is the same for the same `n` on every run.
    static func event(_ index: Int) -> AnalyticsEvent {
        let all = AnalyticsEvent.allCases
        return all[((index % all.count) + all.count) % all.count]
    }

    static func events(_ range: Range<Int>) -> [AnalyticsEvent] {
        range.map(event)
    }

    /// A sink that logs to the file at `url`, stamped by a fixed clock unless one is given.
    static func sink(at url: URL, capacity: Int = 50, maximumFileBytes: Int = LocalAnalyticsSink.defaultMaximumFileBytes,
                     clock: ManualDateProvider = Fixture.clock()) -> LocalAnalyticsSink {
        LocalAnalyticsSink(capacity: capacity, fileURL: url, maximumFileBytes: maximumFileBytes, clock: clock)
    }
}
