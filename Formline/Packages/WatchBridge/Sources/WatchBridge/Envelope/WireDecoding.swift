/// Decoding helpers that turn every failure into a `WatchCodingError` naming the field.
///
/// Each wire type reads its fields through these, so what a caller sees does not depend on which decoder is
/// used or on how that decoder words its own errors.
enum WireDecoding {
    /// Longest token carried inside an error.
    static let maximumTokenLength = 64

    /// A token cut to `maximumTokenLength` characters, for carrying inside an error.
    static func clipped(_ token: String) -> String {
        String(token.prefix(maximumTokenLength))
    }

    /// Dotted path of a field, e.g. `"message.state.phase"`. Empty for the top level.
    static func path(_ codingPath: [any CodingKey], appending key: (any CodingKey)? = nil) -> String {
        var names = codingPath.map(\.stringValue)
        if let key { names.append(key.stringValue) }
        return names.joined(separator: ".")
    }

    /// The keyed container of `decoder`, or `malformed` when the value there is not an object.
    static func container<Key: CodingKey>(of decoder: any Decoder, keyedBy type: Key.Type) throws(WatchCodingError) -> KeyedDecodingContainer<Key> {
        do {
            return try decoder.container(keyedBy: type)
        } catch {
            throw .malformed(path: path(decoder.codingPath))
        }
    }

    /// A field that must be present. A `WatchCodingError` thrown while reading a nested value passes through
    /// unchanged; anything else becomes `malformed` with this field's path.
    static func required<Value: Decodable, Key: CodingKey>(
        _ type: Value.Type, forKey key: Key, in container: KeyedDecodingContainer<Key>
    ) throws(WatchCodingError) -> Value {
        do {
            return try container.decode(type, forKey: key)
        } catch let error as WatchCodingError {
            throw error
        } catch {
            throw .malformed(path: path(container.codingPath, appending: key))
        }
    }

    /// A field that may be absent (or null). Present with the wrong type is still `malformed`.
    static func optional<Value: Decodable, Key: CodingKey>(
        _ type: Value.Type, forKey key: Key, in container: KeyedDecodingContainer<Key>
    ) throws(WatchCodingError) -> Value? {
        do {
            return try container.decodeIfPresent(type, forKey: key)
        } catch let error as WatchCodingError {
            throw error
        } catch {
            throw .malformed(path: path(container.codingPath, appending: key))
        }
    }

    /// A token field. A token that is not a case of `type` is `unknownValue`, not `malformed`:
    /// the payload is well formed, it is just from a build that knows more.
    static func enumeration<Value: RawRepresentable, Key: CodingKey>(
        _ type: Value.Type, forKey key: Key, in container: KeyedDecodingContainer<Key>
    ) throws(WatchCodingError) -> Value where Value.RawValue == String {
        let token = try required(String.self, forKey: key, in: container)
        guard let value = Value(rawValue: token) else {
            throw .unknownValue(field: path(container.codingPath, appending: key), value: clipped(token))
        }
        return value
    }
}
