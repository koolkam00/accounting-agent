/// Wire form: an object with a `kind` token and exactly one payload key.
///
/// ```
/// {"kind":"remoteCommand","command":"start"}
/// {"kind":"captureState","state":{"phase":"armed","readiness":{…}}}
/// {"kind":"checkpoint","checkpoint":"recordingStarted"}
/// {"kind":"liveForm","sample":{"cadenceStepsPerMinute":172}}
/// ```
extension WatchMessage: Codable {
    enum CodingKeys: String, CodingKey {
        case kind
        case command
        case state
        case checkpoint
        case sample
    }

    /// Reads a message.
    /// - Throws: `WatchCodingError.unknownMessageKind` for a kind this build does not know,
    ///   `WatchCodingError.unknownValue` for a command, phase or checkpoint it does not know,
    ///   `WatchCodingError.malformed` for a missing or mistyped field.
    public init(from decoder: any Decoder) throws {
        let container = try WireDecoding.container(of: decoder, keyedBy: CodingKeys.self)
        let token = try WireDecoding.required(String.self, forKey: .kind, in: container)
        guard let kind = Kind(rawValue: token) else {
            throw WatchCodingError.unknownMessageKind(WireDecoding.clipped(token))
        }
        switch kind {
        case .remoteCommand:
            self = .remoteCommand(try WireDecoding.enumeration(WatchRemoteCommand.self, forKey: .command, in: container))
        case .captureState:
            self = .captureState(try WireDecoding.required(WatchCaptureState.self, forKey: .state, in: container))
        case .checkpoint:
            self = .checkpoint(try WireDecoding.enumeration(WatchCheckpointKind.self, forKey: .checkpoint, in: container))
        case .liveForm:
            self = .liveForm(try WireDecoding.required(LiveFormSample.self, forKey: .sample, in: container))
        }
    }

    /// Writes the kind token and the one payload key that belongs to it.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind.rawValue, forKey: .kind)
        switch self {
        case .remoteCommand(let command):
            try container.encode(command.rawValue, forKey: .command)
        case .captureState(let state):
            try container.encode(state, forKey: .state)
        case .checkpoint(let checkpoint):
            try container.encode(checkpoint.rawValue, forKey: .checkpoint)
        case .liveForm(let sample):
            try container.encode(sample, forKey: .sample)
        }
    }
}
