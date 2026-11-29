/// A personal cadence range: 5 % to 10 % above the runner's own cadence, each end rounded to a whole step
/// per minute. There is deliberately no fixed target anywhere in Formline.
public struct CadenceRange: Sendable, Equatable {
    /// The low end of the range is 5 % above the current cadence.
    public static let lowerIncrease = 0.05
    /// The high end of the range is 10 % above the current cadence.
    public static let upperIncrease = 0.10
    /// Cadences outside this window are not turned into a range (the measurement is implausible for running).
    public static let plausibleCadence = 100.0...260.0

    /// Steps per minute.
    public let lower: Int
    /// Steps per minute.
    public let upper: Int

    /// `nil` when `currentCadence` is not a plausible running cadence.
    public init?(currentCadence: Double) {
        guard currentCadence.isFinite, Self.plausibleCadence.contains(currentCadence) else { return nil }
        lower = Int((currentCadence * (1 + Self.lowerIncrease)).rounded())
        upper = Int((currentCadence * (1 + Self.upperIncrease)).rounded())
    }

    /// For example "168–176".
    public var text: String { "\(lower)–\(upper)" }
}
