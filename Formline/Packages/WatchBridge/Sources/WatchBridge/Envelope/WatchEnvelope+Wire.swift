import Foundation

/// The two forms an envelope travels in. Both are written by the same `encode(to:)` and read by the same
/// `init(from:)`, so they hold exactly the same fields and can never drift apart.
///
/// Whatever the two encoders return, the matching decoder of the same build reads: an envelope that would be
/// refused on arrival for its size is refused here, before it is sent.
extension WatchEnvelope {
    /// Largest payload that is written or read, in bytes of the JSON form. A real envelope is well under 2 KB.
    public static let maximumEncodedBytes = 65_536

    // MARK: Data

    /// The envelope as UTF-8 JSON with sorted keys: equal envelopes give identical bytes.
    /// - Throws: `WatchCodingError.encodingFailed` when `sentAt` is not a finite time,
    ///   `WatchCodingError.payloadTooLarge` when the bytes would exceed `maximumEncodedBytes`.
    public func encodedData() throws(WatchCodingError) -> Data {
        guard sentAt.timeIntervalSinceReferenceDate.isFinite else { throw .encodingFailed }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(self) else { throw .encodingFailed }
        guard data.count <= Self.maximumEncodedBytes else { throw .payloadTooLarge(data.count) }
        return data
    }

    /// Reads an envelope from `encodedData()` bytes.
    /// - Throws: `WatchCodingError`, and nothing else, for anything that is not an envelope this build can read:
    ///   `.unsupportedSchemaVersion`, `.unknownMessageKind`, `.unknownValue`, `.malformed` or `.payloadTooLarge`.
    public static func decode(data: Data) throws(WatchCodingError) -> WatchEnvelope {
        guard data.count <= maximumEncodedBytes else { throw .payloadTooLarge(data.count) }
        do {
            return try JSONDecoder().decode(WatchEnvelope.self, from: data)
        } catch let error as WatchCodingError {
            throw error
        } catch {
            // The bytes are not JSON at all.
            throw .malformed(path: "")
        }
    }

    // MARK: Property-list dictionary

    /// The envelope as a dictionary of property-list values (strings, numbers, booleans, lists and
    /// dictionaries), the form Apple's Watch link carries.
    ///
    /// The dictionary is made by the property-list encoder, not by reading the JSON form back: a JSON reader may
    /// hold a long decimal in a number type that is rounded differently when the link later writes it out,
    /// and a time or a reading must arrive with every bit it left with.
    /// - Throws: `WatchCodingError.encodingFailed` when `sentAt` is not a finite time,
    ///   `WatchCodingError.payloadTooLarge` when `decode(propertyList:)` would refuse the dictionary for its size.
    public func encodedPropertyList() throws(WatchCodingError) -> [String: Any] {
        guard sentAt.timeIntervalSinceReferenceDate.isFinite else { throw .encodingFailed }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(self),
              let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dictionary = object as? [String: Any],
              let json = Self.jsonData(of: dictionary)
        else { throw .encodingFailed }
        guard json.count <= Self.maximumEncodedBytes else { throw .payloadTooLarge(json.count) }
        return dictionary
    }

    /// Reads an envelope from an `encodedPropertyList()` dictionary.
    ///
    /// As everywhere, the schema version is judged first and on its own: a dictionary in a layout this build
    /// does not know is refused for its version whatever else it holds, including values the version-1 form
    /// never uses.
    /// - Throws: `WatchCodingError`, and nothing else: `.unsupportedSchemaVersion` for a layout this build does
    ///   not read, `.invalidPropertyList` when a version-1 dictionary holds a value the wire form never uses,
    ///   otherwise the same errors as `decode(data:)`.
    public static func decode(propertyList dictionary: [String: Any]) throws(WatchCodingError) -> WatchEnvelope {
        if let version = statedSchemaVersion(of: dictionary), !supportedSchemaVersions.contains(version) {
            throw .unsupportedSchemaVersion(version)
        }
        // The dictionary is turned into the JSON form and read by `decode(data:)`, so there is one reader.
        guard let data = jsonData(of: dictionary) else { throw .invalidPropertyList }
        return try decode(data: data)
    }

    // MARK: Helpers

    /// The JSON form of a dictionary, exactly as `decode(propertyList:)` reads it. `nil` when the dictionary
    /// holds something JSON cannot: a date, raw bytes, a number that is not finite, any other object.
    private static func jsonData(of dictionary: [String: Any]) -> Data? {
        // Checked first: handing a value that is not valid JSON to the serializer is a programmer error there.
        guard JSONSerialization.isValidJSONObject(dictionary) else { return nil }
        return try? JSONSerialization.data(withJSONObject: dictionary)
    }

    /// The schema version a dictionary states, read without looking at any other key. `nil` when the key is
    /// missing or is not a whole number; the full reader then names the problem.
    private static func statedSchemaVersion(of dictionary: [String: Any]) -> Int? {
        let key = CodingKeys.schemaVersion.stringValue
        guard let value = dictionary[key], let data = jsonData(of: [key: value]) else { return nil }
        return (try? JSONDecoder().decode(SchemaVersionProbe.self, from: data))?.schemaVersion
    }

    /// Only the version field, read by the same decoder as the whole envelope so both judge a value alike.
    private struct SchemaVersionProbe: Decodable {
        let schemaVersion: Int
    }
}
