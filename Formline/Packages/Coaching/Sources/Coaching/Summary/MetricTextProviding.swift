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

/// Default formatting: Core's metric names and unit symbols, the runner's unit system and angle convention.
public struct StandardMetricText: MetricTextProviding {
    public let preferences: DisplayPreferences

    public init(preferences: DisplayPreferences = DisplayPreferences()) {
        self.preferences = preferences
    }

    public func name(for metric: MetricID) -> String { metric.displayName }

    public func valueText(_ value: Double, for metric: MetricID) -> String {
        let shown = usesIncludedAngle(metric) ? 180 - value : value
        return compose(NumberText.fixed(converted(shown, metric), decimals: decimals(for: metric)), metric)
    }

    public func deltaText(_ delta: Double, for metric: MetricID) -> String {
        // An included angle falls as flexion rises, so the sign flips with the convention.
        let shown = usesIncludedAngle(metric) ? -delta : delta
        return compose(NumberText.signed(converted(shown, metric), decimals: decimals(for: metric)), metric)
    }

    public func magnitudeText(_ magnitude: Double, for metric: MetricID) -> String {
        compose(NumberText.trimmed(converted(abs(magnitude), metric), maxDecimals: max(1, decimals(for: metric))), metric)
    }

    public func confidenceLabel(for tier: ConfidenceTier) -> String {
        switch tier {
        case .high: "High confidence"
        case .medium: "Medium confidence"
        case .low: "Low confidence"
        case .notReported: "Not reported"
        }
    }

    // MARK: - Rules

    static let centimetersPerInch = 2.54

    private var isImperial: Bool { preferences.units == .imperial }

    /// The included-angle setting applies to the two knee flexion metrics (180° = straight).
    private func usesIncludedAngle(_ metric: MetricID) -> Bool {
        preferences.angleConvention == .included && (metric == .kneeFlexionAtIC || metric == .peakStanceKneeFlexion)
    }

    private func converted(_ value: Double, _ metric: MetricID) -> Double {
        metric.unit == .centimeters && isImperial ? value / Self.centimetersPerInch : value
    }

    private func decimals(for metric: MetricID) -> Int {
        switch metric.unit {
        case .stepsPerMinute, .percentLegLength, .degrees, .milliseconds, .watts, .beatsPerMinute:
            0
        case .centimeters:
            isImperial || metric == .verticalOscillation || metric == .watchVerticalOscillation ? 1 : 0
        case .percent:
            metric == .verticalRatio ? 1 : 0
        case .metersPerSecond:
            2
        }
    }

    private func compose(_ number: String, _ metric: MetricID) -> String {
        switch metric.unit {
        case .degrees: number + metric.unitSymbol
        case .centimeters where isImperial: number + " in"
        default: number + " " + metric.unitSymbol
        }
    }
}

/// Locale-independent number formatting, so summaries are deterministic.
enum NumberText {
    static let minus = "−"

    /// Rounds half away from zero to `decimals` places (0…3).
    static func fixed(_ value: Double, decimals: Int) -> String {
        guard value.isFinite, abs(value) < 1e12 else { return "–" }
        let places = min(max(decimals, 0), 3)
        var scale = 1
        for _ in 0..<places { scale *= 10 }
        let units = Int((abs(value) * Double(scale)).rounded())
        var text = String(units / scale)
        if places > 0 {
            let digits = String(units % scale)
            text += "." + String(repeating: "0", count: places - digits.count) + digits
        }
        return (value < 0 && units != 0 ? minus : "") + text
    }

    /// Like `fixed`, with an explicit "+" for increases. A change that rounds to zero has no sign.
    static func signed(_ value: Double, decimals: Int) -> String {
        let text = fixed(value, decimals: decimals)
        return value > 0 && text.contains(where: { $0 != "0" && $0 != "." }) ? "+" + text : text
    }

    /// Up to `maxDecimals` places with trailing zeros removed: 3 → "3", 2.5 → "2.5".
    static func trimmed(_ value: Double, maxDecimals: Int) -> String {
        var text = fixed(value, decimals: maxDecimals)
        guard text.contains(".") else { return text }
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }
}
