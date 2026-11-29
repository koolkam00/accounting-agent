import Core

/// One reading for the Watch's live form page: the three whole-run metrics the Watch measures while running.
///
/// Units are Core's canonical ones (cadence in steps per minute, times in milliseconds, lengths in
/// centimetres), the same as `MetricID.watchCadence`, `.watchGroundContactTime` and `.watchVerticalOscillation`.
/// Each value is optional because the Watch does not always have one (older models record no ground contact
/// time or vertical oscillation, and none is reported while standing).
///
/// A sample is shown and then forgotten: this package never stores one.
public struct LiveFormSample: Sendable, Equatable, Hashable {
    /// W1, steps per minute.
    public let cadenceStepsPerMinute: Double?
    /// W2, milliseconds.
    public let groundContactTimeMilliseconds: Double?
    /// W3, centimetres.
    public let verticalOscillationCentimeters: Double?

    /// Makes a sample. A value that is not a finite number, or is below zero, is dropped (becomes `nil`):
    /// nothing is shown rather than something that cannot be a measurement. Zero is kept, without a sign.
    public init(cadenceStepsPerMinute: Double? = nil, groundContactTimeMilliseconds: Double? = nil,
                verticalOscillationCentimeters: Double? = nil) {
        self.cadenceStepsPerMinute = Self.measurement(cadenceStepsPerMinute)
        self.groundContactTimeMilliseconds = Self.measurement(groundContactTimeMilliseconds)
        self.verticalOscillationCentimeters = Self.measurement(verticalOscillationCentimeters)
    }

    /// A sample with no values.
    public static let empty = LiveFormSample()

    /// The Watch metrics a sample can carry, in display order.
    public static let metrics: [MetricID] = [.watchCadence, .watchGroundContactTime, .watchVerticalOscillation]

    /// True when the sample carries no value at all.
    public var isEmpty: Bool {
        cadenceStepsPerMinute == nil && groundContactTimeMilliseconds == nil && verticalOscillationCentimeters == nil
    }

    /// The value for a Watch metric, in that metric's canonical unit. `nil` when the sample has no value for it,
    /// and for every metric a sample does not carry.
    public func value(for metric: MetricID) -> Double? {
        switch metric {
        case .watchCadence: cadenceStepsPerMinute
        case .watchGroundContactTime: groundContactTimeMilliseconds
        case .watchVerticalOscillation: verticalOscillationCentimeters
        default: nil
        }
    }

    private static func measurement(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= 0 else { return nil }
        // A zero is kept as plain zero: "negative zero" equals zero but would be written, and shown, as "-0".
        return value == 0 ? 0 : value
    }
}

extension LiveFormSample: Codable {
    enum CodingKeys: String, CodingKey {
        case cadenceStepsPerMinute
        case groundContactTimeMilliseconds
        case verticalOscillationCentimeters
    }

    /// Reads a sample and applies the same rule as `init(cadenceStepsPerMinute:groundContactTimeMilliseconds:verticalOscillationCentimeters:)`.
    /// A missing key is a missing value.
    /// - Throws: `WatchCodingError.malformed` naming a field that is present but is not a number.
    public init(from decoder: any Decoder) throws {
        let container = try WireDecoding.container(of: decoder, keyedBy: CodingKeys.self)
        self.init(
            cadenceStepsPerMinute: try WireDecoding.optional(Double.self, forKey: .cadenceStepsPerMinute, in: container),
            groundContactTimeMilliseconds: try WireDecoding.optional(Double.self, forKey: .groundContactTimeMilliseconds, in: container),
            verticalOscillationCentimeters: try WireDecoding.optional(Double.self, forKey: .verticalOscillationCentimeters, in: container)
        )
    }

    /// Writes only the values the sample has; a missing value has no key (never a null).
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(cadenceStepsPerMinute, forKey: .cadenceStepsPerMinute)
        try container.encodeIfPresent(groundContactTimeMilliseconds, forKey: .groundContactTimeMilliseconds)
        try container.encodeIfPresent(verticalOscillationCentimeters, forKey: .verticalOscillationCentimeters)
    }
}
