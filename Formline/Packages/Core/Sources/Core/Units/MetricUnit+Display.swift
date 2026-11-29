import Foundation

extension MetricUnit {
    /// Decimal places shown for a value in this unit. Chosen so the last digit shown is no finer than about a
    /// tenth of the metric's smallest real change — more digits would suggest precision the measurement lacks.
    ///
    /// | unit | decimals | example | reasoning |
    /// |---|---|---|---|
    /// | steps per minute | 0 | `172 spm` | MDC 3 spm |
    /// | % leg length | 0 | `18% leg length` | MDC 2–3 %LL |
    /// | centimetres | 1 | `8.4 cm` | bounce MDC 0.8 cm |
    /// | degrees | 1 | `12.5°` | MDC 2–4°, bands a few degrees wide |
    /// | milliseconds | 0 | `238 ms` | MDC 8–12 ms; one frame is 4–17 ms |
    /// | percent | 1 | `7.9%` | bounce-per-step band is only 6–10 % |
    /// | metres per second | 2 | `3.92 m/s` | 0.01 m/s ≈ 1 s/km of pace |
    /// | watts, beats per minute | 0 | `265 W` | sensor resolution |
    public var displayDecimals: Int {
        switch self {
        case .stepsPerMinute, .percentLegLength, .milliseconds, .watts, .beatsPerMinute: 0
        case .centimeters, .degrees, .percent: 1
        case .metersPerSecond: 2
        }
    }

    /// Unit suffix in metric display. Identical to `MetricID.unitSymbol` for every metric with this unit.
    public var symbol: String {
        switch self {
        case .stepsPerMinute: "spm"
        case .percentLegLength: "% leg length"
        case .centimeters: "cm"
        case .degrees: "°"
        case .milliseconds: "ms"
        case .percent: "%"
        case .metersPerSecond: "m/s"
        case .watts: "W"
        case .beatsPerMinute: "bpm"
        }
    }

    /// False for symbols that attach directly to the number (`12.5°`, `7.9%`, `18% leg length`).
    public var separatesSymbolWithSpace: Bool {
        switch self {
        case .degrees, .percent, .percentLegLength: false
        default: true
        }
    }
}
