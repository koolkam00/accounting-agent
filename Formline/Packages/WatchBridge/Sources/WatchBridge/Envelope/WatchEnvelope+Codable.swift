import Foundation

/// Wire form, schema version 1:
///
/// ```
/// {"schemaVersion":1,"id":"<UUID>","sentAt":<seconds>,"message":{"kind":…}}
/// ```
///
/// `sentAt` is seconds since 2001-01-01T00:00:00Z (Foundation's reference date) as a number, so a time survives
/// the trip bit for bit. Every value is a string, a number, a boolean, a list or an object; there are no nulls.
/// That makes the same form valid both as JSON and as a property list.
extension WatchEnvelope: Codable {
    enum CodingKeys: String, CodingKey {
        case schemaVersion
        case id
        case sentAt
        case message
    }

    /// Reads an envelope. The schema version is read first, and a version outside `supportedSchemaVersions`
    /// stops the reading there: a layout this build does not know is not examined any further.
    /// - Throws: `WatchCodingError` for every problem with the fields. (A decoder may still throw its own
    ///   error when the bytes are not its format at all; `WatchEnvelope.decode(data:)` covers that too.)
    public init(from decoder: any Decoder) throws {
        let container = try WireDecoding.container(of: decoder, keyedBy: CodingKeys.self)
        let version = try WireDecoding.required(Int.self, forKey: .schemaVersion, in: container)
        guard Self.supportedSchemaVersions.contains(version) else {
            throw WatchCodingError.unsupportedSchemaVersion(version)
        }
        let identifier = try WireDecoding.required(String.self, forKey: .id, in: container)
        guard let id = UUID(uuidString: identifier) else {
            throw WatchCodingError.malformed(path: WireDecoding.path(container.codingPath, appending: CodingKeys.id))
        }
        let seconds = try WireDecoding.required(Double.self, forKey: .sentAt, in: container)
        guard seconds.isFinite else {
            throw WatchCodingError.malformed(path: WireDecoding.path(container.codingPath, appending: CodingKeys.sentAt))
        }
        let message = try WireDecoding.required(WatchMessage.self, forKey: .message, in: container)
        self.init(schemaVersion: version, id: id, sentAt: Date(timeIntervalSinceReferenceDate: seconds), message: message)
    }

    /// Writes the four fields. The time is written as a plain number, so the encoder's date setting has no say.
    ///
    /// The version written is always `currentSchemaVersion`, the layout this function writes, not the layout
    /// the envelope was read from. Today the two are the same. Once a build reads more than one layout, an
    /// envelope read in an older one and passed on must still be labelled with the layout it is written in.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.currentSchemaVersion, forKey: .schemaVersion)
        try container.encode(id.uuidString, forKey: .id)
        // Equal envelopes must give equal bytes, and the two zeros are equal times: both are written as 0.
        let seconds = sentAt.timeIntervalSinceReferenceDate
        try container.encode(seconds == 0 ? 0 : seconds, forKey: .sentAt)
        try container.encode(message, forKey: .message)
    }
}
