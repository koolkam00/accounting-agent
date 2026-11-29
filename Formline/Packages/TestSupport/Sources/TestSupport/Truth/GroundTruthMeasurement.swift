import Core
import Foundation

/// Applies `GroundTruthDefinitions` to the continuous model: decides which steps count (those in view, per pass)
/// and where each definition is sampled (exact event times; continuous maxima and means in between).
struct GroundTruthMeasurement: Sendable {
    /// The time during which the runner is in view for one pass, and the body side facing the camera.
    struct PassWindow: Sendable, Equatable {
        var start: Double
        var end: Double
        var nearSide: BodySide
    }

    struct Contact: Sendable, Equatable {
        var side: BodySide
        var initialContact: Double
        var toeOff: Double
        var nextSameFootContact: Double
    }

    let model: SagittalRunnerModel
    let legLengthMeters: Double
    let environment: CaptureEnvironment
    let beltSpeed: Double

    /// Every contact whose initial contact lies inside the window, both feet, in time order.
    func contacts(in window: PassWindow) -> [Contact] {
        var result: [Contact] = []
        let timing = model.timing
        for side in BodySide.allCases {
            let first = timing.stride(side, at: window.start).index
            let last = timing.stride(side, at: window.end).index
            guard first <= last else { continue }
            for index in first...last {
                let contact = timing.initialContact(side, index: index)
                guard contact >= window.start, contact <= window.end else { continue }
                result.append(Contact(side: side, initialContact: contact, toeOff: timing.toeOff(side, index: index),
                                      nextSameFootContact: timing.initialContact(side, index: index + 1)))
            }
        }
        return result.sorted { $0.initialContact < $1.initialContact }
    }

    /// Toe-off times inside the window for one foot (a toe-off can be in view when its contact was not).
    func toeOffs(in window: PassWindow, side: BodySide) -> [Double] {
        let timing = model.timing
        let first = timing.stride(side, at: window.start).index - 1
        let last = timing.stride(side, at: window.end).index
        guard first <= last else { return [] }
        return (first...last).map { timing.toeOff(side, index: $0) }.filter { $0 >= window.start && $0 <= window.end }
    }

    /// The standing heel→toe angle of the model's foot (non-zero only with a lifted heel keypoint).
    var standingFootAngleDegrees: Double {
        let flat = model.stance(.left).foot.placement(heelContact: .zero, pitch: 0)
        return GroundTruthDefinitions.footAngleDegrees(heel: flat.heel, bigToe: flat.bigToe)
    }

    func footStrikeAngleDegrees(side: BodySide, at contactTime: Double) -> Double {
        let foot = model.leg(side, at: contactTime).foot
        return GroundTruthDefinitions.footStrikeAngleDegrees(
            angleAtContact: GroundTruthDefinitions.footAngleDegrees(heel: foot.heel, bigToe: foot.bigToe),
            standingAngle: standingFootAngleDegrees)
    }

    func values(for windows: [PassWindow]) -> [MetricID: Double] {
        var values: [MetricID: Double] = [:]
        let contactsPerPass = windows.map { contacts(in: $0) }

        // S1 — every contact of both feet.
        let cadence = GroundTruthDefinitions.cadenceSPM(initialContactTimesPerPass: contactsPerPass.map { $0.map(\.initialContact) })
        values[.cadence] = cadence

        // S2, S3, S4, S9 at the initial contact of near-side steps; S5, S6 over their whole stance.
        var landing: [Double] = []
        var shank: [Double] = []
        var kneeAtContact: [Double] = []
        var strike: [Double] = []
        var peakKnee: [Double] = []
        var trunk: [Double] = []
        // S7 per step, S8 per contact, both feet.
        var oscillation: [Double] = []
        var contactTimes: [Double] = []
        var dutyFactors: [Double] = []

        for (window, contacts) in zip(windows, contactsPerPass) {
            for contact in contacts {
                let stanceInView = contact.toeOff <= window.end
                if stanceInView {
                    contactTimes.append(GroundTruthDefinitions.groundContactTimeMs(initialContact: contact.initialContact, toeOff: contact.toeOff))
                    if contact.nextSameFootContact <= window.end {
                        dutyFactors.append(GroundTruthDefinitions.dutyFactorPercent(
                            contactSeconds: contact.toeOff - contact.initialContact,
                            strideSeconds: contact.nextSameFootContact - contact.initialContact))
                    }
                }
                guard contact.side == window.nearSide else { continue }
                let leg = model.leg(contact.side, at: contact.initialContact)
                let distance = GroundTruthDefinitions.footLandingDistanceMeters(heel: leg.foot.heel, hipMid: model.pelvis.position(at: contact.initialContact))
                landing.append(GroundTruthDefinitions.percentOfLegLength(meters: distance, legLengthMeters: legLengthMeters))
                shank.append(GroundTruthDefinitions.shankAngleDegrees(knee: leg.knee, ankle: leg.ankle))
                kneeAtContact.append(GroundTruthDefinitions.kneeFlexionDegrees(hip: leg.hip, knee: leg.knee, ankle: leg.ankle))
                strike.append(footStrikeAngleDegrees(side: contact.side, at: contact.initialContact))
                guard stanceInView else { continue }
                let stance = contact.initialContact...contact.toeOff
                peakKnee.append(ContinuousSearch.maximum(over: stance, samples: 200) { model.kneeFlexionDegrees(contact.side, at: $0) }.value)
                trunk.append(ContinuousSearch.mean(over: stance, intervals: 200) {
                    GroundTruthDefinitions.trunkLeanDegrees(hipMid: model.pelvis.position(at: $0), shoulderMid: model.shoulderMid(at: $0))
                })
            }
            // A step: one initial contact to the next (which is the other foot's).
            for (current, next) in zip(contacts, contacts.dropFirst()) {
                let step = current.initialContact...next.initialContact
                let highest = ContinuousSearch.maximum(over: step, samples: 120) { model.pelvis.height(at: $0) }.value
                let lowest = ContinuousSearch.minimum(over: step, samples: 120) { model.pelvis.height(at: $0) }.value
                oscillation.append(100 * GroundTruthDefinitions.verticalOscillation(highestHipMid: highest, lowestHipMid: lowest))
            }
        }

        values[.footLandingDistance] = Stats.median(landing)
        values[.shankAngleAtIC] = Stats.median(shank)
        values[.kneeFlexionAtIC] = Stats.median(kneeAtContact)
        values[.footStrikeAngle] = Stats.median(strike)
        values[.peakStanceKneeFlexion] = Stats.median(peakKnee)
        values[.trunkLean] = Stats.median(trunk)
        values[.verticalOscillation] = Stats.median(oscillation)
        values[.groundContactTime] = Stats.median(contactTimes)
        values[.dutyFactor] = Stats.median(dutyFactors)

        // S11 — treadmill: the belt speed; overground: hipMid travel ÷ time over the frames in view.
        let speed: Double?
        switch environment {
        case .treadmill:
            speed = beltSpeed
        case .outdoor:
            var travel = 0.0
            var seconds = 0.0
            for window in windows where window.end > window.start {
                travel += model.pelvis.forward(at: window.end) - model.pelvis.forward(at: window.start)
                seconds += window.end - window.start
            }
            speed = seconds > 0 ? GroundTruthDefinitions.speedMetersPerSecond(hipMidTravelMeters: travel, seconds: seconds) : nil
        }
        values[.speed] = speed
        if let speed, let cadence {
            let stepLength = GroundTruthDefinitions.stepLengthCm(speedMetersPerSecond: speed, cadenceSPM: cadence)
            values[.stepLength] = stepLength
            if let oscillation = values[.verticalOscillation] {
                values[.verticalRatio] = GroundTruthDefinitions.verticalRatioPercent(verticalOscillationCm: oscillation, stepLengthCm: stepLength)
            }
        }
        return values
    }
}
