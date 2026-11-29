import Foundation

/// Settings of the race report's change-point search (spec §4.5: "the km where drift began").
public struct RaceReportConfiguration: Sendable, Equatable {
    /// The pace-adjusted series is summarised as one median per bin of this many seconds before the search.
    /// Medians shrug off the outliers a least-squares break search would chase.
    public var binSeconds: TimeInterval
    /// A bin needs at least this many observations to count.
    public var minimumBinSamples: Int
    /// No onset is reported inside the first or last share of the race given here (0.1 = the first and last
    /// 10 % of the bins): with so little on one side, flat-then-drift cannot be told from other shapes.
    public var edgeFraction: Double
    /// …and never with fewer than this many bins on either side.
    public var minimumEdgeBins: Int
    /// How much better "flat, then drifting" must fit than "no drift at all": the F-type ratio
    /// `((SSE_flat − SSE_break) / 2) / (SSE_break / (n − 3))` must exceed this.
    public var breakVersusFlatThreshold: Double
    /// How much better it must fit than "drifting steadily from the start": the ratio
    /// `(SSE_line − SSE_break) / (SSE_break / (n − 3))` must exceed this. A steady drift has no onset to report.
    public var breakVersusLineThreshold: Double
    /// After the first search the pace and grade effects are re-fitted with the break in the model and the
    /// search is repeated, this many times.
    public var refinementPasses: Int

    /// Creates a configuration.
    ///
    /// The two thresholds (16) were set by simulation on synthetic half marathons (600 races per case, contact
    /// time with 6 ms sample noise). With no planted break, a break was reported in 0 of 600 steady races, 0 of
    /// 600 with noise correlated at 0.7 between samples, 0.7 % with noise correlated at 0.95, 0.2 % of races
    /// with a steady drift from the start, and 0.2 % of races with one-sided outliers late on. A planted
    /// 12 ms drift from km 14 was found in every race, within 1.6 km. Weak or early drifts are often NOT
    /// reported (a 3 spm cadence drift from km 15: about half the time) — by design, a missed break is the
    /// cheaper mistake.
    public init(binSeconds: TimeInterval = 60, minimumBinSamples: Int = 3, edgeFraction: Double = 0.1, minimumEdgeBins: Int = 5,
                breakVersusFlatThreshold: Double = 16, breakVersusLineThreshold: Double = 16, refinementPasses: Int = 2) {
        self.binSeconds = binSeconds
        self.minimumBinSamples = minimumBinSamples
        self.edgeFraction = edgeFraction
        self.minimumEdgeBins = minimumEdgeBins
        self.breakVersusFlatThreshold = breakVersusFlatThreshold
        self.breakVersusLineThreshold = breakVersusLineThreshold
        self.refinementPasses = refinementPasses
    }
}
