import Core
import Foundation

/// A value judged against a band.
public struct BandJudgement: Sendable, Equatable {
    public var status: BandStatus
    /// `max(0, |value − nearest edge|) / bandWidth`; 0 inside the band.
    public var distanceOutside: Double

    public init(status: BandStatus, distanceOutside: Double) {
        self.status = status
        self.distanceOutside = distanceOutside
    }

    /// No status and no distance: no value, low confidence, or nothing to judge against.
    public static let notMeasured = BandJudgement(status: .notMeasured, distanceOutside: 0)
}

/// Band statuses of spec §4.1:
/// - `typical` = inside the band (both edges count as inside);
/// - `watch` = outside by ≤ 25 % of the band width;
/// - `outside` = beyond that;
/// - `distanceOutside = max(0, |value − nearest edge|) / bandWidth` (0 when inside), reused by the Focus.
///
/// "Low-confidence values never get a status chip and are never used for the Focus": anything below `medium`
/// is `.notMeasured` with distance 0.
public struct BandClassifier: Sendable {
    /// Share of the band width a value may sit outside and still be `watch`.
    public static let watchFraction = 0.25
    /// Absorbs rounding in the division, so a value that is exactly a quarter of a band width outside is `watch`
    /// even for interpolated (non-representable) band edges.
    static let boundaryTolerance = 1e-9

    public init() {}

    /// `max(0, |value − nearest edge|) / bandWidth`. 0 inside the band, for a non-finite value, or for a band
    /// without width.
    public func distanceOutside(value: Double, band: ValueInterval) -> Double {
        guard value.isFinite, band.width > 0 else { return 0 }
        if value < band.lower { return (band.lower - value) / band.width }
        if value > band.upper { return (value - band.upper) / band.width }
        return 0
    }

    /// Status from the band alone (no confidence, no policy).
    public func classify(value: Double, band: ValueInterval) -> BandJudgement {
        guard value.isFinite else { return .notMeasured }
        if band.contains(value) { return BandJudgement(status: .typical, distanceOutside: 0) }
        // A band without width cannot express "how far outside": anything off it is outside, at distance 0.
        guard band.width > 0 else { return BandJudgement(status: .outside, distanceOutside: 0) }
        let distance = distanceOutside(value: value, band: band)
        let status: BandStatus = distance <= Self.watchFraction + Self.boundaryTolerance ? .watch : .outside
        return BandJudgement(status: status, distanceOutside: distance)
    }

    /// Full rule for one metric value: confidence gate, then the row's status policy, then its overrides.
    ///
    /// - `value == nil` or confidence below `medium` → `.notMeasured`, distance 0.
    /// - `.band` → `classify`; `.watchOnly` → as `.band` but never `outside`; `.alwaysTypical` → `typical`;
    ///   `.descriptive` → `.notMeasured`.
    /// - A matching override (S6 "backward → watch") replaces the status; the distance stays what the band says.
    public func judge(value: Double?, band: ValueInterval?, confidence: ConfidenceTier, policy: StatusPolicy,
                      overrides: [StatusOverride] = []) -> BandJudgement {
        guard let value, value.isFinite, confidence >= .medium else { return .notMeasured }
        var judgement: BandJudgement
        switch policy {
        case .alwaysTypical:
            judgement = BandJudgement(status: .typical, distanceOutside: 0)
        case .descriptive:
            judgement = .notMeasured
        case .band:
            judgement = band.map { classify(value: value, band: $0) } ?? .notMeasured
        case .watchOnly:
            judgement = band.map { classify(value: value, band: $0) } ?? .notMeasured
            if judgement.status == .outside { judgement.status = .watch }
        }
        if let override = overrides.first(where: { $0.when.matches(value, threshold: $0.threshold) }) {
            judgement.status = override.status
        }
        return judgement
    }
}
