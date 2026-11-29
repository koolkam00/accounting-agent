import Core

/// Turns numbers into the exact strings shown to the runner. Summaries and share cards go through this, so the
/// app can inject the same presenter its results screen uses and the numbers always match what is on screen.
public protocol MetricTextProviding: Sendable {
    /// For example "Cadence".
    func name(for metric: MetricID) -> String
    /// A value in the metric's canonical unit, e.g. `172` → "172 spm".
    func valueText(_ value: Double, for metric: MetricID) -> String
    /// A signed change in the canonical unit, e.g. `14` → "+14 ms".
    func deltaText(_ delta: Double, for metric: MetricID) -> String
    /// An unsigned size in the canonical unit, e.g. the smallest real change `3` → "3 spm".
    func magnitudeText(_ magnitude: Double, for metric: MetricID) -> String
    /// For example "High confidence".
    func confidenceLabel(for tier: ConfidenceTier) -> String
}

/// Default formatting. Every number goes through Core's `UnitFormat`, the one formatter the whole app shares, so
/// a value reads the same in a summary, on a share card and on the results screen: same decimals
/// (`MetricUnit.displayDecimals`), same unit symbols, the runner's unit system and angle convention.
public struct StandardMetricText: MetricTextProviding {
    /// The runner's unit system and angle convention.
    public let preferences: DisplayPreferences

    /// - Parameter preferences: Defaults to metric units and flexion angles (0° = straight).
    public init(preferences: DisplayPreferences = DisplayPreferences()) {
        self.preferences = preferences
    }

    /// Core's user-facing metric name (`MetricID.displayName`).
    public func name(for metric: MetricID) -> String { metric.displayName }

    /// `UnitFormat.value`, or `UnitFormat.angle` for the joint angles that follow the angle convention
    /// (`MetricID.followsAngleConvention`: 20° of knee flexion reads "160.0°" in the included convention).
    public func valueText(_ value: Double, for metric: MetricID) -> String {
        if metric.followsAngleConvention {
            return UnitFormat.angle(flexionDegrees: value, convention: preferences.angleConvention)
        }
        return UnitFormat.value(value, unit: metric.unit, system: preferences.units)
    }

    /// `UnitFormat.signedDelta`. An included angle falls as flexion rises, so for joint angles the sign follows
    /// the angle convention (`UnitFormat.angleDelta`).
    public func deltaText(_ delta: Double, for metric: MetricID) -> String {
        if metric.followsAngleConvention {
            return UnitFormat.angleDelta(flexionDelta: delta, convention: preferences.angleConvention)
        }
        return UnitFormat.signedDelta(delta, unit: metric.unit, system: preferences.units)
    }

    /// The absolute size, formatted like a value. The angle convention never changes a size.
    public func magnitudeText(_ magnitude: Double, for metric: MetricID) -> String {
        UnitFormat.value(abs(magnitude), unit: metric.unit, system: preferences.units)
    }

    /// "High confidence", "Medium confidence", "Low confidence" or "Not reported".
    public func confidenceLabel(for tier: ConfidenceTier) -> String {
        switch tier {
        case .high: "High confidence"
        case .medium: "Medium confidence"
        case .low: "Low confidence"
        case .notReported: "Not reported"
        }
    }
}
