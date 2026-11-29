/// What the iPhone tells the Watch remote about the capture: the phase, and how the live checks stand.
///
/// Sent from the iPhone to the Watch whenever either part changes. Each message replaces the one before it;
/// when two arrive out of order, the envelope with the later `sentAt` wins.
public struct WatchCaptureState: Sendable, Equatable, Hashable {
    /// Where the capture flow is.
    public var phase: WatchCapturePhase
    /// How the live checks stand. `WatchReadinessSummary.noChecks` in phases that run none.
    public var readiness: WatchReadinessSummary

    /// Makes a capture state.
    public init(phase: WatchCapturePhase, readiness: WatchReadinessSummary) {
        self.phase = phase
        self.readiness = readiness
    }

    /// The iPhone is not on the capture screen.
    public static let inactive = WatchCaptureState(phase: .inactive, readiness: .noChecks)
}

extension WatchCaptureState: Codable {
    enum CodingKeys: String, CodingKey {
        case phase
        case readiness
    }

    /// Reads a capture state.
    /// - Throws: `WatchCodingError.unknownValue` for a phase this build does not know,
    ///   `WatchCodingError.malformed` for a missing or mistyped field.
    public init(from decoder: any Decoder) throws {
        let container = try WireDecoding.container(of: decoder, keyedBy: CodingKeys.self)
        self.init(
            phase: try WireDecoding.enumeration(WatchCapturePhase.self, forKey: .phase, in: container),
            readiness: try WireDecoding.required(WatchReadinessSummary.self, forKey: .readiness, in: container)
        )
    }

    /// Writes the phase token and the readiness summary.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(phase.rawValue, forKey: .phase)
        try container.encode(readiness, forKey: .readiness)
    }
}
