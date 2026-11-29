import Core
import Foundation
import TestSupport
@testable import GaitKit

/// Detected events of one kind against synthetic ground truth.
struct EventComparison {
    /// detected − truth for every matched pair, milliseconds (positive = detected late).
    var errorsMs: [Double] = []
    /// Truth events far enough from the ends of their pass that the detector must find them.
    var expected = 0
    var missedExpected = 0
    /// Detected events with no truth event of the same foot within the matching distance.
    var unmatchedDetections = 0

    /// A detection further than this from every truth event is not a match.
    static let matchingDistance: TimeInterval = 0.12
    /// A contact is expected when the swing before it and its settling are in view: it lies at least this long
    /// after the start of its pass …
    static let leadIn: TimeInterval = 0.30
    /// … and this long before its end.
    static let leadOut: TimeInterval = 0.15

    var count: Int { errorsMs.count }
    var meanMs: Double { errorsMs.isEmpty ? 0 : errorsMs.reduce(0, +) / Double(errorsMs.count) }
    var meanAbsoluteMs: Double { errorsMs.isEmpty ? 0 : errorsMs.map { abs($0) }.reduce(0, +) / Double(errorsMs.count) }
    var worstMs: Double { errorsMs.map { abs($0) }.max() ?? 0 }

    mutating func merge(_ other: EventComparison) {
        errorsMs += other.errorsMs
        expected += other.expected
        missedExpected += other.missedExpected
        unmatchedDetections += other.unmatchedDetections
    }

    static func compare(_ kind: GaitEventKind, analysis: GaitAnalysis, run: SyntheticRun) -> EventComparison {
        var result = EventComparison()
        let frames = run.track.frames
        for pass in run.truth.passes {
            let start = frames[pass.firstFrameIndex].timestamp
            let end = frames[pass.lastFrameIndex].timestamp
            func inPass(_ event: GaitEvent) -> Bool { event.time >= start && event.time <= end }
            for side in BodySide.allCases {
                let truth = run.truth.events.filter { $0.kind == kind && $0.side == side && inPass($0) }
                let truthContacts = run.truth.events.filter { $0.kind == .initialContact && $0.side == side && inPass($0) }
                let detected = analysis.events.filter { $0.kind == kind && $0.side == side && inPass($0) }
                var used = Set<Int>()
                for event in truth {
                    var isExpected = event.time >= start + leadIn && event.time <= end - leadOut
                    if kind == .toeOff {
                        // A toe-off is expected when the contact it ends was expected.
                        let contact = truthContacts.last { $0.time < event.time }
                        isExpected = event.time <= end - leadOut && (contact.map { $0.time >= start + leadIn } ?? false)
                    }
                    var best: (index: Int, error: Double)?
                    for (index, candidate) in detected.enumerated() where !used.contains(index) {
                        let error = candidate.time - event.time
                        if abs(error) <= matchingDistance, abs(error) < abs(best?.error ?? .infinity) { best = (index, error) }
                    }
                    if isExpected { result.expected += 1 }
                    if let best {
                        used.insert(best.index)
                        result.errorsMs.append(best.error * 1000)
                    } else if isExpected {
                        result.missedExpected += 1
                    }
                }
                result.unmatchedDetections += detected.count - used.count
            }
        }
        return result
    }
}
