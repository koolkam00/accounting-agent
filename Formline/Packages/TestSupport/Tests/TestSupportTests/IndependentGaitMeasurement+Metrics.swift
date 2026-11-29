import Core
import Foundation
import TestSupport

/// Every MVP side-view metric (S1–S9, S11) re-measured from pixels, summarised the way spec §4.6.4 says
/// ("median" over steps; angle metrics from near-side steps only, timing from both feet).
extension IndependentGaitMeasurement {
    /// - Parameters:
    ///   - legLengthCm: `RunnerProfile.legLengthCm` (for %LL).
    ///   - beltSpeed: the entered treadmill belt speed; `nil` overground.
    ///   - standingFootAngle: the calibration's standing heel→toe angle per foot (S9 subtracts it).
    func metricValues(legLengthCm: Double, beltSpeed: Double?, standingFootAngle: (BodySide) -> Double) -> [MetricID: Double] {
        var landing: [Double] = []
        var shank: [Double] = []
        var kneeAtContact: [Double] = []
        var peakKnee: [Double] = []
        var trunk: [Double] = []
        var strike: [Double] = []
        var contactTimes: [Double] = []
        var dutyFactors: [Double] = []
        for contact in contacts {
            let pass = passes[contact.passIndex]
            if let start = contact.initialContact, let end = contact.toeOff {
                contactTimes.append((end - start) * 1000)                     // S8: "TO − IC"
                let nextSameFoot = contacts.compactMap { other -> Double? in
                    guard other.side == contact.side, other.passIndex == contact.passIndex, let time = other.initialContact, time > start else { return nil }
                    return time
                }.min()
                if let nextSameFoot { dutyFactors.append(100 * (end - start) / (nextSameFoot - start)) }    // "stance ÷ stride time"
            }
            guard contact.side == pass.nearSide, let start = contact.initialContact else { continue }
            if let metres = footLandingMeters(contact) { landing.append(100 * (metres * 100) / legLengthCm) }
            if let angle = shankAngleDegrees(contact) { shank.append(angle) }
            if let angle = kneeFlexionDegrees(side: contact.side, at: start, pass: pass) { kneeAtContact.append(angle) }
            if let angle = peakStanceKneeFlexionDegrees(contact) { peakKnee.append(angle) }
            if let angle = meanStanceTrunkLeanDegrees(contact) { trunk.append(angle) }
            if let angle = footAngleDegrees(side: contact.side, at: start, pass: pass) { strike.append(angle - standingFootAngle(contact.side)) }
        }

        // S1 and S7 walk the contacts of each pass in time order.
        var oscillation: [Double] = []
        var stepIntervals = 0
        var stepSeconds = 0.0
        for index in passes.indices {
            let times = contacts.filter { $0.passIndex == index }.compactMap(\.initialContact).sorted()
            for (start, end) in zip(times, times.dropFirst()) {
                if let range = verticalOscillationCm(from: start, to: end, pass: passes[index]) { oscillation.append(range) }
            }
            if let first = times.first, let last = times.last, times.count >= 2 {
                stepIntervals += times.count - 1
                stepSeconds += last - first
            }
        }

        var values: [MetricID: Double] = [:]
        values[.footLandingDistance] = Self.median(landing)
        values[.shankAngleAtIC] = Self.median(shank)
        values[.kneeFlexionAtIC] = Self.median(kneeAtContact)
        values[.peakStanceKneeFlexion] = Self.median(peakKnee)
        values[.trunkLean] = Self.median(trunk)
        values[.footStrikeAngle] = Self.median(strike)
        values[.groundContactTime] = Self.median(contactTimes)
        values[.dutyFactor] = Self.median(dutyFactors)
        values[.verticalOscillation] = Self.median(oscillation)
        if stepSeconds > 0 { values[.cadence] = Double(stepIntervals) / stepSeconds * 60 }
        values[.speed] = beltSpeed ?? overgroundSpeed()                       // S11: "treadmill: entered belt speed"
        if let speed = values[.speed], let cadence = values[.cadence] {
            let stepLengthCm = 100 * speed / (cadence / 60)                   // "Step length = speed ÷ (cadence/60)"
            values[.stepLength] = stepLengthCm
            if let range = values[.verticalOscillation] { values[.verticalRatio] = 100 * range / stepLengthCm }
        }
        return values
    }

    /// The spec's S1 formula read literally: "count(IC) ÷ (t_lastIC − t_firstIC) × 60", per pass, pooled.
    func literalSpecCadence() -> Double? {
        var count = 0
        var seconds = 0.0
        for index in passes.indices {
            let times = contacts.filter { $0.passIndex == index }.compactMap(\.initialContact).sorted()
            guard let first = times.first, let last = times.last, times.count >= 2 else { continue }
            count += times.count
            seconds += last - first
        }
        return seconds > 0 ? Double(count) / seconds * 60 : nil
    }
}

extension IndependentGaitMeasurement {
    /// Convenience for a synthetic run: metadata exactly as a pipeline would receive it.
    func metricValues(for run: SyntheticRun) -> [MetricID: Double] {
        metricValues(legLengthCm: run.profile.legLengthCm ?? .nan,
                     beltSpeed: run.capture.treadmillBeltSpeedMetersPerSecond,
                     standingFootAngle: { run.capture.calibration?.standingFootAngle($0) ?? 0 })
    }
}
