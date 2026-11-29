import Foundation

/// The JSON dialect of an export: pretty-printed, keys sorted, dates as `ExportTimestamp` text.
/// Use `makeDecoder()` to read an export back.
public enum ExportCoding {
    /// The encoder every file of an export is written with.
    public static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(ExportTimestamp.string(from: date))
        }
        return encoder
    }

    /// Reads what `makeEncoder()` wrote. A date that is not `ExportTimestamp` text fails to decode.
    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            guard let date = ExportTimestamp.date(from: text) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a UTC ISO 8601 timestamp: \(text)")
            }
            return date
        }
        return decoder
    }
}
