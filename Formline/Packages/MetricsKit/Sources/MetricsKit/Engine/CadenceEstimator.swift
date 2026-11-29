import Core
import Foundation

/// Step timing shared by S1 (cadence), S11 (step length) and S7 (vertical ratio).
struct CadenceEstimate: Sendable, Equatable {
    /// Seconds between consecutive initial contacts (either foot) within one pass; one entry per step.
    var stepTimes: [Double]
    /// Mean `keypointConfidence` of the contacts used.
    var eventConfidence: Double

    var stepCount: Int { stepTimes.count }

    /// Steps ÷ time × 60. `nil` without at least one step.
    var stepsPerMinute: Double? {
        let seconds = stepTimes.reduce(0, +)
        guard !stepTimes.isEmpty, seconds > 0 else { return nil }
        return Double(stepTimes.count) / seconds * 60
    }

    /// Cadence of each single step, spm.
    var perStepCadences: [Double] { stepTimes.map { 60 / $0 } }
}

/// **S1 Cadence** — spec: "count(IC) ÷ (t_lastIC − t_firstIC) × 60".
///
/// N contacts span N − 1 steps, so the count used is the number of INTERVALS between consecutive contacts;
/// dividing the raw contact count by the same time span would overstate cadence by N/(N − 1). Passes are pooled
/// as total intervals ÷ total time, because steps never span two passes. Contacts of both feet count (far-leg
/// steps count for cadence and timing).
enum CadenceEstimator {
    static func estimate(gait: GaitAnalysis) -> CadenceEstimate {
        var contactsByPass: [Int: [GaitEvent]] = [:]
        if gait.steps.isEmpty {
            // No segmentation available: fall back to the raw contact events, grouped by the pass they fall in.
            for event in gait.events where event.kind == .initialContact {
                let pass = gait.passes.first { $0.contains(frameIndex: event.frameIndex) }?.index ?? 0
                contactsByPass[pass, default: []].append(event)
            }
        } else {
            // A step rejected for implausible timing is most likely a false detection; every other contact counts.
            for step in gait.steps where step.rejection != .implausibleTiming {
                contactsByPass[step.passIndex, default: []].append(step.initialContact)
            }
        }
        var stepTimes: [Double] = []
        var confidenceSum = 0.0
        var confidenceCount = 0
        for pass in contactsByPass.keys.sorted() {
            let contacts = (contactsByPass[pass] ?? []).sorted { $0.time < $1.time }
            guard contacts.count >= 2 else { continue }
            for (current, next) in zip(contacts, contacts.dropFirst()) where next.time > current.time {
                stepTimes.append(next.time - current.time)
            }
            for contact in contacts {
                confidenceSum += contact.keypointConfidence
                confidenceCount += 1
            }
        }
        return CadenceEstimate(stepTimes: stepTimes, eventConfidence: confidenceCount > 0 ? confidenceSum / Double(confidenceCount) : 0)
    }
}
