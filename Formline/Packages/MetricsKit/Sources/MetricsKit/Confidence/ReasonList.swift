import Core
import Foundation

/// Reasons in first-seen order, without repeats.
struct ReasonList: Sendable, Equatable {
    private(set) var values: [ConfidenceReason] = []

    var isEmpty: Bool { values.isEmpty }

    mutating func add(_ reason: ConfidenceReason) {
        if !values.contains(reason) { values.append(reason) }
    }

    mutating func add(contentsOf reasons: [ConfidenceReason]) {
        for reason in reasons { add(reason) }
    }
}
