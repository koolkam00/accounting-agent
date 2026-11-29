import Core
import Foundation

/// Builds the personal baseline for a clip from the runner's earlier sessions.
///
/// Spec §4.1: "After 3 comparable sessions, a metric's primary band becomes the runner's rolling band (median ±
/// 1.5 × IQR of their last 6 comparable sessions). The population band becomes secondary."
///
/// How that is applied:
/// - "Comparable" is `ComparabilityEvaluator` with no blockers against the current clip (same view, same
///   environment, speed within 10 % — so a personal band is automatically a band for this pace).
/// - Only sessions captured no later than the current clip count, and never the current clip itself.
/// - Fewer than 3 comparable sessions → no personal band for any metric.
/// - Per metric, only values with medium confidence or better count; the most recent 6 such sessions are used,
///   and at least 3 are needed. A metric that was rarely measured well keeps its population band.
/// - A personal band is never narrower than ± the metric's MDC: three near-identical sessions must not turn
///   ordinary measurement noise into "outside your usual range". (Needs the catalog; without it, bands of zero
///   width are dropped instead.)
public struct PersonalBaselineBuilder: Sendable {
    /// Comparable sessions needed before a personal band exists.
    public static let minimumSessions = 3
    /// Most recent comparable sessions that form the band.
    public static let windowSize = 6
    /// Band half-width in IQRs.
    public static let iqrMultiplier = 1.5

    private let bands: BandsCatalog?
    private let comparability: ComparabilityEvaluator

    /// Without a catalog there is no MDC floor on the band width.
    public init() {
        bands = nil
        comparability = ComparabilityEvaluator()
    }

    /// With the catalog, a personal band is never narrower than ± the metric's MDC.
    public init(bands: BandsCatalog, comparability: ComparabilityEvaluator = ComparabilityEvaluator()) {
        self.bands = bands
        self.comparability = comparability
    }

    /// - Parameters:
    ///   - current: the clip about to be analysed.
    ///   - speed: its running speed, when known (treadmill belt speed, or GaitKit's estimate).
    ///   - history: the runner's finished sessions, in any order.
    public func baseline(for current: CaptureMetadata, speed: Double?, history: [SessionAnalysis]) -> PersonalBaseline {
        let snapshot = ComparabilityEvaluator.Snapshot(capture: current, speedMetersPerSecond: speed)
        let comparable = history
            .filter { session in
                session.capture.id != current.id
                    && session.capture.capturedAt <= current.capturedAt
                    && comparability.assess(ComparabilityEvaluator.Snapshot(session: session), snapshot).isComparable
            }
            .sorted { lhs, rhs in
                // Most recent first; ties broken by identifier so the result never depends on input order.
                if lhs.capture.capturedAt != rhs.capture.capturedAt { return lhs.capture.capturedAt > rhs.capture.capturedAt }
                if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
                return lhs.id.uuidString < rhs.id.uuidString
            }
        guard comparable.count >= Self.minimumSessions else {
            return PersonalBaseline(comparableSessionCount: comparable.count)
        }
        var entries: [MetricID: PersonalBaseline.Entry] = [:]
        for metric in MetricID.allCases {
            let values: [Double] = comparable.compactMap { session in
                guard let value = session.value(for: metric), value.confidence.tier >= .medium, let number = value.value,
                      number.isFinite else { return nil }
                return number
            }
            let window = Array(values.prefix(Self.windowSize))
            guard window.count >= Self.minimumSessions, let median = Stats.median(window), let iqr = Stats.iqr(window) else { continue }
            var halfWidth = Self.iqrMultiplier * iqr
            if let floor = bands?.minimumDetectableChange(for: metric, fpsTier: current.fpsTier) {
                halfWidth = max(halfWidth, floor)
            }
            guard halfWidth > 0 else { continue }
            entries[metric] = PersonalBaseline.Entry(band: ValueInterval(lower: median - halfWidth, upper: median + halfWidth),
                                                     median: median, iqr: iqr, sessionCount: window.count)
        }
        return PersonalBaseline(comparableSessionCount: comparable.count, entries: entries)
    }
}
