import Core
import Foundation

/// The seed speed-aware bands of spec §4: cadence and ground contact time per running speed, linearly
/// interpolated between rows and clamped at the ends (never extrapolated).
public struct SpeedBandTable: Codable, Sendable, Equatable {
    /// The two quantities the table carries.
    public enum Column: String, Codable, Sendable, CaseIterable {
        case cadence
        case groundContactTime
    }

    /// One closed interval, canonical unit of its metric.
    public struct Limits: Codable, Sendable, Equatable {
        public var lower: Double
        public var upper: Double

        public init(lower: Double, upper: Double) {
            self.lower = lower
            self.upper = upper
        }
    }

    /// One speed and the two bands that apply at it.
    public struct Row: Codable, Sendable, Equatable {
        /// Running speed in m/s.
        public var speed: Double
        /// Steps per minute.
        public var cadence: Limits
        /// Milliseconds.
        public var groundContactTime: Limits

        public init(speed: Double, cadence: Limits, groundContactTime: Limits) {
            self.speed = speed
            self.cadence = cadence
            self.groundContactTime = groundContactTime
        }

        /// The band of one column in this row.
        public func limits(_ column: Column) -> Limits {
            switch column {
            case .cadence: cadence
            case .groundContactTime: groundContactTime
            }
        }
    }

    /// Evidence grade(s) of the table itself (grade C placeholders until validation data replaces them).
    public var grades: [EvidenceGrade]
    /// Ascending by speed.
    public var rows: [Row]

    public init(grades: [EvidenceGrade], rows: [Row]) {
        self.grades = grades
        self.rows = rows
    }

    /// The band at `speed`: each edge is interpolated linearly between the two neighbouring rows; below the first
    /// row and above the last the nearest row is used unchanged. `nil` for an empty or unsorted table or a
    /// non-finite speed.
    public func band(_ column: Column, atSpeed speed: Double) -> ValueInterval? {
        let speeds = rows.map(\.speed)
        guard let lower = Interpolation.piecewiseLinear(at: speed, xs: speeds, ys: rows.map { $0.limits(column).lower }),
              let upper = Interpolation.piecewiseLinear(at: speed, xs: speeds, ys: rows.map { $0.limits(column).upper })
        else { return nil }
        return ValueInterval(lower: lower, upper: upper)
    }

    /// The slowest and fastest speeds the table covers.
    public var speedRange: ClosedRange<Double>? {
        guard let first = rows.first?.speed, let last = rows.last?.speed, first <= last else { return nil }
        return first...last
    }
}
