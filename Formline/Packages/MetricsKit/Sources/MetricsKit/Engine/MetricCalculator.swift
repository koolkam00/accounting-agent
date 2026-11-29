import Core
import Foundation

/// One catalog row of spec §4.2 / §4.3. Adding a metric means adding one type that conforms and listing it in
/// `MetricCalculatorRegistry.all`; confidence, bands, status, intervals and view gating come from the engine.
protocol MetricCalculator: Sendable {
    /// The quantities this row reports, e.g. `[.verticalOscillation, .verticalRatio]`.
    var metrics: [MetricID] { get }
    /// One measurement per entry of `metrics` (a missing one is reported as not measured).
    func measure(in context: MeasurementContext) -> [RawMeasurement]
}

enum MetricCalculatorRegistry {
    /// MVP rows. The v1.1 rows (S10, S12, S13, R1–R4) plug in here, one type each; their data rows already
    /// exist in bands.json and their flags gate them in `MetricsEngine`.
    static let all: [any MetricCalculator] = [
        CadenceCalculator(),
        FootLandingDistanceCalculator(),
        ShankAngleCalculator(),
        KneeFlexionAtContactCalculator(),
        PeakStanceKneeFlexionCalculator(),
        TrunkLeanCalculator(),
        VerticalOscillationCalculator(),
        GroundContactCalculator(),
        FootStrikeCalculator(),
        SpeedCalculator(),
    ]
}
