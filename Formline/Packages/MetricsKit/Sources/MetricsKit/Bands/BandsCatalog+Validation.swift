import Core
import Foundation

extension BandsCatalog {
    /// Every camera metric (side and rear view) must have a row; Watch metrics have none.
    public static var requiredMetrics: [MetricID] {
        MetricID.allCases.filter { $0.source != .watch }
    }

    /// Checks the whole catalog. Throws the first problem found, in a fixed order, so failures are reproducible.
    public func validate() throws {
        guard version >= 1 else { throw BandsCatalogError.invalidVersion(version) }
        try validateSpeedTable()
        for metric in Self.requiredMetrics where metrics[metric] == nil {
            throw BandsCatalogError.missingMetric(metric)
        }
        for metric in MetricID.allCases {
            try metrics[metric]?.validate(as: metric)
        }
    }

    private func validateSpeedTable() throws {
        guard !speedTable.rows.isEmpty else { throw BandsCatalogError.emptySpeedTable }
        guard defaultSpeedMetersPerSecond.isFinite else { throw BandsCatalogError.nonFiniteNumber("defaultSpeedMetersPerSecond") }
        guard !speedTable.grades.isEmpty, speedTable.grades.count <= 2 else {
            throw BandsCatalogError.malformed("the speed table needs one or two evidence grades")
        }
        var previousSpeed = -Double.infinity
        for row in speedTable.rows {
            guard row.speed.isFinite else { throw BandsCatalogError.nonFiniteNumber("speed table") }
            guard row.speed > previousSpeed else { throw BandsCatalogError.unsortedSpeedTable }
            previousSpeed = row.speed
            for column in SpeedBandTable.Column.allCases {
                let limits = row.limits(column)
                let place = "speed \(row.speed) \(column.rawValue)"
                guard limits.lower.isFinite, limits.upper.isFinite else { throw BandsCatalogError.nonFiniteNumber(place) }
                guard limits.lower < limits.upper else { throw BandsCatalogError.invertedBand(place) }
            }
        }
        guard speedTable.rows.contains(where: { $0.speed == defaultSpeedMetersPerSecond }) else {
            throw BandsCatalogError.missingSpeedRow(defaultSpeedMetersPerSecond)
        }
    }
}
