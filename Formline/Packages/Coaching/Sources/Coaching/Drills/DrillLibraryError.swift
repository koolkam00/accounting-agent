import Core

/// What is wrong with a single drill record.
public enum DrillProblem: String, Sendable, Equatable, CaseIterable {
    /// The id is not lowercase letters and digits in groups separated by single hyphens.
    case idNotKebabCase
    /// A title, summary, dosage, cue, media name, step or equipment entry is empty.
    case emptyText
    /// Fewer than 3 or more than 6 steps.
    case stepCountOutOfRange
    /// Not within 1…20 minutes.
    case minutesOutOfRange
    /// The drill targets no Focus pair, so no plan could ever offer it.
    case noTargets
    /// The same Focus pair is listed twice.
    case duplicateTarget
}

/// Why a drill file was rejected. The library is all-or-nothing: one bad record rejects the file.
public enum DrillLibraryError: Error, Equatable, Sendable {
    /// Not valid JSON, or a field has the wrong shape or an unknown enum value.
    case malformed(String)
    /// Two drills share this id.
    case duplicateID(String)
    /// `targets[].metric` is not a `MetricID` raw value.
    case unknownMetric(drillID: String, key: String)
    /// `targets[].direction` is neither `aboveBand` nor `belowBand`.
    case unknownDirection(drillID: String, value: String)
    /// The pair can never be a Focus (for example S9 foot strike: no pattern is recommended).
    case ineligibleTarget(drillID: String, metric: MetricID, direction: FocusDirection)
    /// One record breaks a rule of the drill format.
    case invalidDrill(id: String, problem: DrillProblem)
}
