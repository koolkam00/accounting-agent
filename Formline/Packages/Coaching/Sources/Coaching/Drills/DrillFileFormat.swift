import Core
import Foundation

/// On-disk shape of `drills.json`. Target metrics and directions are read as plain strings so an unknown key
/// becomes a precise `DrillLibraryError` instead of a generic decoding failure.
struct DrillFile: Decodable {
    struct Target: Decodable {
        var metric: String
        var direction: String
    }

    struct Record: Decodable {
        var id: String
        var title: String
        var summary: String
        var category: DrillCategory
        var level: DrillLevel
        var minutes: Int
        var dosage: String
        var steps: [String]
        var cue: String
        var equipment: [String]
        var treadmillFriendly: Bool
        var targets: [Target]
        var media: String
        var release: ReleaseStage

        func drill() throws -> Drill {
            var resolved: [FocusTarget] = []
            for target in targets {
                guard let metric = MetricID(rawValue: target.metric) else {
                    throw DrillLibraryError.unknownMetric(drillID: id, key: target.metric)
                }
                guard let direction = FocusDirection(rawValue: target.direction) else {
                    throw DrillLibraryError.unknownDirection(drillID: id, value: target.direction)
                }
                resolved.append(FocusTarget(metric: metric, direction: direction))
            }
            return Drill(id: id, title: title, summary: summary, category: category, level: level, minutes: minutes,
                         dosage: dosage, steps: steps, cue: cue, equipment: equipment, treadmillFriendly: treadmillFriendly,
                         targets: resolved, media: media, release: release)
        }
    }

    var version: Int
    var drills: [Record]
}

enum DrillValidator {
    static let stepCountRange = 3...6
    static let minutesRange = 1...20

    /// Throws the first problem found in `drills`, in file order.
    static func validate(_ drills: [Drill]) throws {
        var seen = Set<String>()
        for drill in drills {
            guard seen.insert(drill.id).inserted else { throw DrillLibraryError.duplicateID(drill.id) }
            if let problem = problem(in: drill) {
                throw DrillLibraryError.invalidDrill(id: drill.id, problem: problem)
            }
            for target in drill.targets where !FocusCatalog.isEligible(target) {
                throw DrillLibraryError.ineligibleTarget(drillID: drill.id, metric: target.metric, direction: target.direction)
            }
        }
    }

    static func problem(in drill: Drill) -> DrillProblem? {
        if !isKebabCase(drill.id) { return .idNotKebabCase }
        let required = [drill.title, drill.summary, drill.dosage, drill.cue, drill.media] + drill.steps + drill.equipment
        if required.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { return .emptyText }
        if !stepCountRange.contains(drill.steps.count) { return .stepCountOutOfRange }
        if !minutesRange.contains(drill.minutes) { return .minutesOutOfRange }
        if drill.targets.isEmpty { return .noTargets }
        if Set(drill.targets).count != drill.targets.count { return .duplicateTarget }
        return nil
    }

    /// Lowercase letters and digits in groups separated by single hyphens, e.g. `a-march`.
    static func isKebabCase(_ id: String) -> Bool {
        guard !id.isEmpty else { return false }
        let groups = id.split(separator: "-", omittingEmptySubsequences: false)
        return groups.allSatisfy { group in
            !group.isEmpty && group.unicodeScalars.allSatisfy { scalar in
                (scalar.value >= 97 && scalar.value <= 122) || (scalar.value >= 48 && scalar.value <= 57)
            }
        }
    }
}
