import Core

/// What is wrong with a single drill record.
public enum DrillProblem: String, Sendable, Equatable, CaseIterable {
    case idNotKebabCase
    case emptyText
    /// Fewer than 3 or more than 6 steps.
    case stepCountOutOfRange
    /// Not within 1…20 minutes.
    case minutesOutOfRange
    case noTargets
    case duplicateTarget
}

/// Why a drill file was rejected. The library is all-or-nothing: one bad record rejects the file.
public enum DrillLibraryError: Error, Equatable, Sendable {
    /// Not valid JSON, or a field has the wrong shape or an unknown enum value.
    case malformed(String)
    case duplicateID(String)
    /// `targets[].metric` is not a `MetricID` raw value.
    case unknownMetric(drillID: String, key: String)
    /// `targets[].direction` is neither `aboveBand` nor `belowBand`.
    case unknownDirection(drillID: String, value: String)
    /// The pair can never be a Focus (for example S9 foot strike: no pattern is recommended).
    case ineligibleTarget(drillID: String, metric: MetricID, direction: FocusDirection)
    case invalidDrill(id: String, problem: DrillProblem)
}
