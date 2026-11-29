import Core
import Foundation

/// JSON coding of the payload columns in the SwiftData stores. Dates keep full precision (unlike the export
/// dialect, which is written for people) and a stray non-finite number never makes a record unsaveable.
enum PayloadCoding {
    static func encode<Value: Encodable>(_ value: Value) throws -> Data {
        let encoder = JSONEncoder()
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        return try encoder.encode(value)
    }

    /// Throws `StoreError.corruptPayload` naming the record when the payload cannot be decoded.
    static func decode<Value: Decodable>(_ type: Value.Type, from data: Data, kind: RecordKind, id: String) throws -> Value {
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        do {
            return try decoder.decode(type, from: data)
        } catch {
            throw StoreError.corruptPayload(kind, id: id)
        }
    }
}
