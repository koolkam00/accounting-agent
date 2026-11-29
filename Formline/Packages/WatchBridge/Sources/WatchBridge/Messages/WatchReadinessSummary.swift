/// The iPhone's live capture checks, boiled down to what fits on a Watch face.
///
/// The iPhone is the authority: it runs the checks and sends this summary. The Watch only shows it.
/// A value always satisfies: `0 ≤ passedCheckCount ≤ totalCheckCount`, at most `maximumBlockingChecks`
/// identifiers of at most `maximumIdentifierLength` characters each, and never `isReady` while a blocking
/// check is listed.
public struct WatchReadinessSummary: Sendable, Equatable, Hashable {
    /// Most blocking checks carried in one summary. A Watch face has room for one or two.
    public static let maximumBlockingChecks = 8
    /// Longest check identifier carried, in characters; longer ones are cut. CaptureKit's identifiers are short
    /// plain tokens, so this keeps a message small. (The hard limit on a message is
    /// `WatchEnvelope.maximumEncodedBytes`, which the encoders enforce.)
    public static let maximumIdentifierLength = 64

    /// True when every check that must pass has passed, so recording may start.
    public let isReady: Bool
    /// How many live checks pass right now.
    public let passedCheckCount: Int
    /// How many live checks are running.
    public let totalCheckCount: Int
    /// Identifiers of the checks that stop the capture, most important first. They are the raw values of
    /// CaptureKit's live-check identifiers: opaque tokens to this package, never text to show.
    public let blockingCheckIDs: [String]

    /// Makes a summary, repairing values that contradict each other rather than passing them on:
    /// counts below zero become zero, `passedCheckCount` is capped at `totalCheckCount`, the list of blocking
    /// checks is cut to the limits above, and a summary that lists a blocking check is not ready.
    public init(isReady: Bool, passedCheckCount: Int, totalCheckCount: Int, blockingCheckIDs: [String] = []) {
        let total = max(0, totalCheckCount)
        let blocking = blockingCheckIDs
            .prefix(Self.maximumBlockingChecks)
            .map { String($0.prefix(Self.maximumIdentifierLength)) }
        self.totalCheckCount = total
        self.passedCheckCount = min(total, max(0, passedCheckCount))
        self.blockingCheckIDs = blocking
        self.isReady = isReady && blocking.isEmpty
    }

    /// For phases in which no live check runs (the camera is not live: `inactive`, `setup`, `reviewing`,
    /// `cancelled`, `failed`): not ready, nothing checked.
    public static let noChecks = WatchReadinessSummary(isReady: false, passedCheckCount: 0, totalCheckCount: 0)

    /// How many live checks do not pass right now.
    public var failingCheckCount: Int { totalCheckCount - passedCheckCount }
}

extension WatchReadinessSummary: Codable {
    enum CodingKeys: String, CodingKey {
        case isReady
        case passedCheckCount
        case totalCheckCount
        case blockingCheckIDs
    }

    /// Reads a summary and repairs it exactly as `init(isReady:passedCheckCount:totalCheckCount:blockingCheckIDs:)` does.
    /// - Throws: `WatchCodingError.malformed` naming the field that is missing or has the wrong type.
    public init(from decoder: any Decoder) throws {
        let container = try WireDecoding.container(of: decoder, keyedBy: CodingKeys.self)
        self.init(
            isReady: try WireDecoding.required(Bool.self, forKey: .isReady, in: container),
            passedCheckCount: try WireDecoding.required(Int.self, forKey: .passedCheckCount, in: container),
            totalCheckCount: try WireDecoding.required(Int.self, forKey: .totalCheckCount, in: container),
            blockingCheckIDs: try WireDecoding.optional([String].self, forKey: .blockingCheckIDs, in: container) ?? []
        )
    }

    /// Writes all four fields; `blockingCheckIDs` is written even when empty.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(isReady, forKey: .isReady)
        try container.encode(passedCheckCount, forKey: .passedCheckCount)
        try container.encode(totalCheckCount, forKey: .totalCheckCount)
        try container.encode(blockingCheckIDs, forKey: .blockingCheckIDs)
    }
}
