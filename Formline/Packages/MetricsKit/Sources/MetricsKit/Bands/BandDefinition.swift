import Core
import Foundation

/// Where a metric's population band comes from: fixed numbers, or a column of the speed table.
///
/// JSON: `{ "lower": 10, "upper": 25 }` or `{ "speedColumn": "cadence" }`.
public enum BandDefinition: Codable, Sendable, Equatable {
    case fixed(lower: Double, upper: Double)
    case speedTable(SpeedBandTable.Column)

    private enum CodingKeys: String, CodingKey {
        case lower
        case upper
        case speedColumn
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let column = try container.decodeIfPresent(SpeedBandTable.Column.self, forKey: .speedColumn) {
            self = .speedTable(column)
        } else {
            self = .fixed(lower: try container.decode(Double.self, forKey: .lower),
                          upper: try container.decode(Double.self, forKey: .upper))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .fixed(let lower, let upper):
            try container.encode(lower, forKey: .lower)
            try container.encode(upper, forKey: .upper)
        case .speedTable(let column):
            try container.encode(column, forKey: .speedColumn)
        }
    }

    /// True when the band moves with running speed (S1, S8).
    public var isSpeedAware: Bool {
        if case .speedTable = self { return true }
        return false
    }
}

/// How a metric's status is decided (§4.1 and the "Band" column of §4.2 / §4.3).
public enum StatusPolicy: String, Codable, Sendable, CaseIterable {
    /// typical / watch / outside against the band.
    case band
    /// S9: "No pattern is correct. Status always typical."
    case alwaysTypical
    /// No band: the value is described, never judged (`notMeasured`), unless a status override matches.
    case descriptive
    /// S13: "> 10 % watch" — outside the band is `watch`, never `outside`.
    case watchOnly
}
