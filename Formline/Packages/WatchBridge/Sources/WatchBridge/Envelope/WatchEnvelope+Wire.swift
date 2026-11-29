import Foundation

/// The two forms an envelope travels in. Both are written by the same `encode(to:)` and read by the same
/// `init(from:)`, so they hold exactly the same fields and can never drift apart.
extension WatchEnvelope {
    /// Largest payload `decode(data:)` reads. A real envelope is well under 2 KB.
    public static let maximumEncodedBytes = 65_536

    // MARK: Data

    /// The envelope as UTF-8 JSON with sorted keys: equal envelopes give identical bytes.
    /// - Throws: `WatchCodingError.encodingFailed` when `sentAt` is not a finite time. Nothing else can fail.
    public func encodedData() throws(WatchCodingError) -> Data {
        guard sentAt.timeIntervalSinceReferenceDate.isFinite else { throw .encodingFailed }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        do {
            return try encoder.encode(self)
        } catch {
            throw .encodingFailed
        }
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
    /// - Throws: `WatchCodingError.encodingFailed` when `sentAt` is not a finite time.
    public func encodedPropertyList() throws(WatchCodingError) -> [String: Any] {
        guard sentAt.timeIntervalSinceReferenceDate.isFinite else { throw .encodingFailed }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(self),
              let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dictionary = object as? [String: Any]
        else { throw .encodingFailed }
        return dictionary
    }

    /// Reads an envelope from an `encodedPropertyList()` dictionary.
    /// - Throws: `WatchCodingError`, and nothing else: `.invalidPropertyList` when the dictionary holds a value
    ///   the wire form never uses, otherwise the same errors as `decode(data:)`.
    public static func decode(propertyList dictionary: [String: Any]) throws(WatchCodingError) -> WatchEnvelope {
        // The dictionary is turned into the JSON form and read by `decode(data:)`, so there is one reader.
        // Checked first: handing a value that is not valid JSON to the serializer is a programmer error there.
        guard JSONSerialization.isValidJSONObject(dictionary) else { throw .invalidPropertyList }
        guard let data = try? JSONSerialization.data(withJSONObject: dictionary) else { throw .invalidPropertyList }
        return try decode(data: data)
    }
}
