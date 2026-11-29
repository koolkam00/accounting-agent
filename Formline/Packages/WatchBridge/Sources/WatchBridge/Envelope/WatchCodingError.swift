/// Every way reading or writing a `WatchEnvelope` can fail. Nothing in this package crashes on bad input.
///
/// The texts carried by the cases are for logs and tests, never for the runner.
public enum WatchCodingError: Error, Equatable, Sendable, Hashable {
    /// The envelope was written with a schema version this build cannot read (older than it supports, or newer).
    /// Nothing else in the payload was examined.
    case unsupportedSchemaVersion(Int)
    /// The message kind is not one this build knows. Carries the kind token, cut to 64 characters.
    case unknownMessageKind(String)
    /// A known message carries a token this build does not know (a command, phase or checkpoint).
    /// `field` is the dotted path of the field, e.g. `"message.command"`; `value` is the token, cut to 64 characters.
    case unknownValue(field: String, value: String)
    /// A field is missing or has the wrong type. `path` is its dotted path, e.g. `"message.state.phase"`;
    /// it is empty when the payload as a whole could not be read.
    case malformed(path: String)
    /// The payload is larger than `WatchEnvelope.maximumEncodedBytes`. Carries its size in bytes.
    /// Thrown when reading, and when writing an envelope that the other side would then refuse to read.
    case payloadTooLarge(Int)
    /// The dictionary holds a value the wire form never uses: a date, raw bytes, a number that is not finite,
    /// or an object that is not a property-list type. It was not examined any further.
    case invalidPropertyList
    /// The envelope could not be written, which only happens when `sentAt` is not a finite time.
    case encodingFailed
}
