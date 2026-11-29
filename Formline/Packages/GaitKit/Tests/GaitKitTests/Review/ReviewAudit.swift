import Core
import Foundation
import GaitKit
import TestSupport

/// Timing errors of one kind of event against ground truth, gathered by the review harness.
struct ReviewTally: Sendable {
    /// detected − truth, milliseconds, one per matched pair (positive = detected late).
    var errorsMs: [Double] = []
    /// Truth events the detector is obliged to find (far enough from the ends of their pass).
    var obliged = 0
    var missed = 0
    /// Detections that pair with no truth event.
    var invented = 0

    mutating func add(_ other: ReviewTally) {
        errorsMs += other.errorsMs
        obliged += other.obliged
        missed += other.missed
        invented += other.invented
    }

    var count: Int { errorsMs.count }
    var bias: Double { Stats.mean(errorsMs) ?? 0 }
    var spread: Double { Stats.standardDeviation(errorsMs) ?? 0 }
    var meanAbsolute: Double { Stats.mean(errorsMs.map { abs($0) }) ?? 0 }
    var percentile95: Double { Stats.quantile(errorsMs.map { abs($0) }, 0.95) ?? 0 }
    var worst: Double { errorsMs.map { abs($0) }.max() ?? 0 }

    func row(fps: Double) -> String {
        let frames = fps / 1000
        return String(format: "n=%4d bias %+6.1f sd %5.1f MAE %5.1f (%.2f fr) p95 %5.1f worst %5.1f (%.2f fr) missed %d/%d invented %d",
                      count, bias, spread, meanAbsolute, meanAbsolute * frames, percentile95, worst, worst * frames, missed, obliged, invented)
    }
}

/// The review's own comparison of detected events with ground truth.
///
/// Differences from the author's `EventComparison`, on purpose: pairs are formed nearest-first over ALL candidate
/// pairs (not in truth order), the pairing distance is 50 ms (not 120 ms), so an event that is 3 frames off at
/// 60 fps counts as one miss plus one invention, and the "must be found" margins are tighter (0.25 s after the
/// start of a pass, 0.10 s before its end).
enum ReviewAudit {
    struct Window: Sendable {
        var start: TimeInterval
        var end: TimeInterval
    }

    static let pairingDistance: TimeInterval = 0.050
    static let leadIn: TimeInterval = 0.25
    static let leadOut: TimeInterval = 0.10

    /// The stretches of time in which the runner is in view, from the truth passes.
    static func windows(of run: SyntheticRun) -> [Window] {
        run.truth.passes.map { Window(start: run.track.frames[$0.firstFrameIndex].timestamp, end: run.track.frames[$0.lastFrameIndex].timestamp) }
    }

    static func tally(_ kind: GaitEventKind, detected: [GaitEvent], truth: [GaitEvent], windows: [Window],
                      pairingDistance: TimeInterval = ReviewAudit.pairingDistance) -> ReviewTally {
        var result = ReviewTally()
        for side in BodySide.allCases {
            let truthTimes = truth.filter { $0.kind == kind && $0.side == side }.map(\.time).sorted()
            let truthContacts = truth.filter { $0.kind == .initialContact && $0.side == side }.map(\.time).sorted()
            let detectedTimes = detected.filter { $0.kind == kind && $0.side == side }.map(\.time).sorted()

            var candidates: [(truth: Int, detected: Int, error: Double)] = []
            for (truthIndex, truthTime) in truthTimes.enumerated() {
                for (detectedIndex, detectedTime) in detectedTimes.enumerated() where abs(detectedTime - truthTime) <= pairingDistance {
                    candidates.append((truthIndex, detectedIndex, detectedTime - truthTime))
                }
            }
            candidates.sort { abs($0.error) < abs($1.error) }
            var pairedTruth = Set<Int>()
            var pairedDetected = Set<Int>()
            for candidate in candidates where !pairedTruth.contains(candidate.truth) && !pairedDetected.contains(candidate.detected) {
                pairedTruth.insert(candidate.truth)
                pairedDetected.insert(candidate.detected)
                result.errorsMs.append(candidate.error * 1000)
            }
            result.invented += detectedTimes.count - pairedDetected.count

            for (truthIndex, truthTime) in truthTimes.enumerated() {
                guard let window = windows.first(where: { truthTime >= $0.start && truthTime <= $0.end }) else { continue }
                var isObliged = truthTime >= window.start + leadIn && truthTime <= window.end - leadOut
                if kind == .toeOff {
                    // A toe-off must be found when the contact it ends had to be found.
                    let contact = truthContacts.last { $0 < truthTime }
                    isObliged = truthTime <= window.end - leadOut && (contact.map { $0 >= window.start + leadIn } ?? false)
                }
                guard isObliged else { continue }
                result.obliged += 1
                if !pairedTruth.contains(truthIndex) { result.missed += 1 }
            }
        }
        return result
    }

    static func tally(_ kind: GaitEventKind, analysis: GaitAnalysis, run: SyntheticRun) -> ReviewTally {
        tally(kind, detected: analysis.events, truth: run.truth.events, windows: windows(of: run))
    }

    /// Contact-time errors (detected TO − IC minus true TO − IC), milliseconds, for every detected step that has a
    /// toe-off and whose contact pairs with a truth contact of the same foot.
    static func contactTimeErrorsMs(analysis: GaitAnalysis, truth: [GaitEvent]) -> [Double] {
        var errors: [Double] = []
        for step in analysis.steps {
            guard let detectedContactTime = step.contactTime else { continue }
            let contacts = truth.filter { $0.kind == .initialContact && $0.side == step.side }
            guard let contact = contacts.min(by: { abs($0.time - step.initialContact.time) < abs($1.time - step.initialContact.time) }),
                  abs(contact.time - step.initialContact.time) <= pairingDistance,
                  let toeOff = truth.first(where: { $0.kind == .toeOff && $0.side == step.side && $0.time > contact.time }),
                  toeOff.time - contact.time < 0.6 else { continue }
            errors.append((detectedContactTime - (toeOff.time - contact.time)) * 1000)
        }
        return errors
    }
}
