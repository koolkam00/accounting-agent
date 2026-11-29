import Core
import Foundation

/// Reference bands, evidence grades, MDC priors, required steps, confidence rules and status policies for every
/// camera metric, decoded from `Resources/Bands/bands.json`. The values are data ("configurable", spec §4):
/// nothing in MetricsKit hard-codes a band, a threshold from the tables or an MDC.
public struct BandsCatalog: Codable, Sendable, Equatable {
    /// Recorded in `AnalysisVersion.bands`.
    public var version: Int
    /// Free text about where the numbers come from. Not shown to runners.
    public var notes: String?
    /// The speed row used when the runner's speed is unknown (spec: 3.3 m/s).
    public var defaultSpeedMetersPerSecond: Double
    /// The seed speed-aware bands (cadence, ground contact time).
    public var speedTable: SpeedBandTable
    /// One row per reported quantity, keyed by `MetricID`.
    public var metrics: [MetricID: MetricBandEntry]

    public init(version: Int, notes: String? = nil, defaultSpeedMetersPerSecond: Double, speedTable: SpeedBandTable,
                metrics: [MetricID: MetricBandEntry]) {
        self.version = version
        self.notes = notes
        self.defaultSpeedMetersPerSecond = defaultSpeedMetersPerSecond
        self.speedTable = speedTable
        self.metrics = metrics
    }

    // MARK: - Decoding

    /// Decodes and validates `bands.json`.
    /// - Throws: `BandsCatalogError` — unknown metric keys, inverted bands, missing rows and every other defect
    ///   are typed; nothing is repaired silently.
    public static func decode(_ data: Data) throws -> BandsCatalog {
        let catalog: BandsCatalog
        do {
            catalog = try JSONDecoder().decode(BandsCatalog.self, from: data)
        } catch let error as BandsCatalogError {
            throw error
        } catch {
            throw BandsCatalogError.malformed(String(describing: error))
        }
        try catalog.validate()
        return catalog
    }

    private enum CodingKeys: String, CodingKey {
        case version
        case notes
        case defaultSpeedMetersPerSecond
        case speedTable
        case metrics
    }

    /// Decodes the JSON shape. An unknown key under `metrics` throws `BandsCatalogError.unknownMetricKey`.
    /// Use `decode(_:)`, which also validates.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        notes = try container.decodeIfPresent(String.self, forKey: .notes)
        defaultSpeedMetersPerSecond = try container.decode(Double.self, forKey: .defaultSpeedMetersPerSecond)
        speedTable = try container.decode(SpeedBandTable.self, forKey: .speedTable)
        // Keys are decoded as plain strings first so that an unknown key is reported by name.
        let rows = try container.decode([String: MetricBandEntry].self, forKey: .metrics)
        var decoded: [MetricID: MetricBandEntry] = [:]
        for key in rows.keys.sorted() {
            guard let metric = MetricID(rawValue: key) else { throw BandsCatalogError.unknownMetricKey(key) }
            decoded[metric] = rows[key]
        }
        metrics = decoded
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encodeIfPresent(notes, forKey: .notes)
        try container.encode(defaultSpeedMetersPerSecond, forKey: .defaultSpeedMetersPerSecond)
        try container.encode(speedTable, forKey: .speedTable)
        var rows: [String: MetricBandEntry] = [:]
        for (metric, entry) in metrics { rows[metric.rawValue] = entry }
        try container.encode(rows, forKey: .metrics)
    }

    // MARK: - Lookups

    /// The whole row for a metric; `nil` for Watch metrics, which have none.
    public func entry(for metric: MetricID) -> MetricBandEntry? { metrics[metric] }

    /// The population band for a metric, with its evidence grades. Speed-aware for S1 and S8 (interpolated between
    /// the rows of the speed table, clamped at the ends); `nil` for descriptive metrics.
    /// - Parameter speed: running speed in m/s; `nil` (unknown) uses the default 3.3 m/s row.
    public func populationBand(for metric: MetricID, speed: Double?) -> AppliedBand? {
        guard let entry = metrics[metric], let definition = entry.band else { return nil }
        switch definition {
        case .fixed(let lower, let upper):
            return AppliedBand(primary: ValueInterval(lower: lower, upper: upper), source: .population, grades: entry.grades)
        case .speedTable(let column):
            let lookupSpeed = usableSpeed(speed) ?? defaultSpeedMetersPerSecond
            guard let interval = speedTable.band(column, atSpeed: lookupSpeed) else { return nil }
            return AppliedBand(primary: interval, source: .population, grades: entry.grades)
        }
    }

    /// True when the metric's band comes from the speed table (S1, S8).
    public func isSpeedAware(_ metric: MetricID) -> Bool {
        metrics[metric]?.band?.isSpeedAware ?? false
    }

    /// True when a speed-aware band had to fall back to the default row because `speed` is unknown.
    public func usesDefaultSpeedRow(for metric: MetricID, speed: Double?) -> Bool {
        isSpeedAware(metric) && usableSpeed(speed) == nil
    }

    /// The MDC prior ("smallest real change") in the metric's canonical unit; `nil` when the spec gives none for
    /// this metric or frame-rate tier.
    public func minimumDetectableChange(for metric: MetricID, fpsTier: FPSTier) -> Double? {
        metrics[metric]?.minimumDetectableChange?.value(for: fpsTier)
    }

    /// Valid steps needed for full weight in confidence term (b). 1 for metrics without a row.
    public func requiredSteps(for metric: MetricID) -> Int {
        max(1, metrics[metric]?.requiredSteps ?? 1)
    }

    /// The row's confidence ceilings and downgrades; no rules for a metric without a row.
    public func confidenceRules(for metric: MetricID) -> ConfidenceRules {
        metrics[metric]?.confidence ?? .none
    }

    /// How the metric's status is decided; `.descriptive` for a metric without a row.
    public func statusPolicy(for metric: MetricID) -> StatusPolicy {
        metrics[metric]?.statusPolicy ?? .descriptive
    }

    /// Threshold flags of the row (S2 > 30 %LL, S3 > 12°, S4 < 8°, …).
    public func annotationRules(for metric: MetricID) -> [AnnotationRule] {
        metrics[metric]?.annotations ?? []
    }

    /// Statuses the row forces beyond a threshold (S6 backward → watch).
    public func statusOverrides(for metric: MetricID) -> [StatusOverride] {
        metrics[metric]?.statusOverrides ?? []
    }

    /// S9 pattern thresholds.
    public var footStrikeThresholds: FootStrikeThresholds? {
        metrics[.footStrikeAngle]?.footStrike
    }

    /// The "±" of an estimate at this frame rate (S8 at 60 fps: 17 ms); `nil` when the value is a measurement.
    public func estimatePlusMinus(for metric: MetricID, fpsTier: FPSTier) -> Double? {
        metrics[metric]?.estimatePlusMinusByFrameRate?[fpsTier.rawValue]
    }

    private func usableSpeed(_ speed: Double?) -> Double? {
        guard let speed, speed.isFinite, speed > 0 else { return nil }
        return speed
    }
}
