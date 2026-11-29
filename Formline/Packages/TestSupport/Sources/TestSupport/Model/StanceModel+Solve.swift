import Core
import Foundation

extension StanceModel {
    /// What a stance has to achieve. Everything else (rocker duration, heel-off time, late-stance knee curve) is solved.
    struct Request: Sendable, Equatable {
        var referenceContactTime: Double
        var contactTime: Double
        /// Heel x − hip x at initial contact, metres.
        var landingDistance: Double
        /// Sole pitch at initial contact, radians.
        var strikePitch: Double
    }

    /// Foot placement at the instant of initial contact for a strike pitch, in the stance frame, and the toe pivot
    /// used for the rest of the stance.
    static func landing(foot: FootGeometry, strikePitch: Double) -> (placement: FootPlacement, toePivot: Vector2, heelWhenFlat: Vector2) {
        if strikePitch >= 0 {
            let placement = foot.placement(heelContact: .zero, pitch: strikePitch)
            return (placement, Vector2(x: foot.length, y: 0), .zero)
        }
        // Toe-first: the heel is in the air above x = 0 and the toe is on the ground.
        let toe = Vector2(x: foot.length * cos(strikePitch), y: 0)
        return (foot.placement(toe: toe, pitch: strikePitch), toe, Vector2(x: toe.x - foot.length, y: 0))
    }

    /// Hip height at initial contact that makes the knee flexion at contact equal `kneeFlexion` for the given
    /// landing distance and strike pitch. Throws when the leg cannot reach that far with that knee angle.
    static func hipHeightAtContact(leg: LegGeometry, foot: FootGeometry, landingDistance: Double, strikePitch: Double,
                                   kneeFlexion: Double) throws -> Double {
        let ankle = landing(foot: foot, strikePitch: strikePitch).placement.ankle
        let reach = leg.reach(kneeFlexion: kneeFlexion)
        let horizontal = ankle.x + landingDistance
        guard reach > abs(horizontal) + 1e-6 else {
            throw SyntheticRunnerError.infeasibleKinematics(
                "the foot lands \(Self.centimetres(horizontal)) cm ahead of the hip (at the ankle), further than the leg reaches with the requested knee flexion at contact")
        }
        return ankle.y + (reach * reach - horizontal * horizontal).squareRoot()
    }

    static func make(leg: LegGeometry, foot: FootGeometry, pelvis: PelvisPath, request: Request,
                     tuning: GaitTuning) throws -> StanceModel {
        let contact = landing(foot: foot, strikePitch: request.strikePitch)
        let reachLimit = tuning.reachLimitShare * leg.maxReach
        let hipAtContact = Vector2(x: -request.landingDistance, y: pelvis.height(at: request.referenceContactTime))
        let hipVelocityAtContact = pelvis.velocity(at: request.referenceContactTime)
        let legAtContact = contact.placement.ankle - hipAtContact
        let reachAtContact = legAtContact.length
        guard reachAtContact < reachLimit else {
            throw SyntheticRunnerError.infeasibleKinematics(
                "at initial contact the hip→ankle distance (\(Self.centimetres(reachAtContact)) cm) exceeds the leg's reach")
        }

        // 1. Landing rocker duration: solve the initial pitch rate so the knee flexes at the tuned rate at contact.
        var rockerTime = 0.0
        if abs(request.strikePitch) > 1e-6 {
            let longest = tuning.maximumRockerShareOfStance * request.contactTime
            let flexion = leg.kneeFlexion(reach: reachAtContact)
            let targetReachRate = leg.reachRate(kneeFlexion: flexion) * tuning.kneeFlexionVelocityAtContact
            let pivot: Vector2 = request.strikePitch > 0 ? .zero : contact.toePivot
            let arm = contact.placement.ankle - pivot
            let gain = legAtContact.dot(Vector2(x: -arm.y, y: arm.x))
            rockerTime = longest
            if abs(gain) > 1e-9 {
                let pitchRate = (targetReachRate * reachAtContact + legAtContact.dot(hipVelocityAtContact)) / gain
                let candidate = -3 * request.strikePitch / pitchRate
                if candidate.isFinite, candidate > 0 { rockerTime = candidate }
            }
            rockerTime = min(longest, max(tuning.minimumRockerTime, rockerTime))
        }

        // 2. Toe-off: the hip → ankle → toe chain must span the contact length.
        let hipAtToeOff = Vector2(x: -request.landingDistance + pelvis.speed * request.contactTime,
                                  y: pelvis.height(at: request.referenceContactTime + request.contactTime))
        let span = (hipAtToeOff - contact.toePivot).length
        let neededReach = span / tuning.toeOffReachUse - foot.toeToAnkle
        var toeOffFlexion = tuning.toeOffKneeFlexion
        if leg.reach(kneeFlexion: toeOffFlexion) < neededReach {
            guard neededReach <= leg.reach(kneeFlexion: tuning.minimumToeOffKneeFlexion) else {
                throw SyntheticRunnerError.infeasibleKinematics(
                    "the contact length (speed × contact time = \(Self.centimetres(pelvis.speed * request.contactTime)) cm) is longer than the leg and foot can span; shorten the contact time or land further ahead of the hip")
            }
            toeOffFlexion = leg.kneeFlexion(reach: neededReach)
        }

        // 3. Heel-off candidates: every instant of the flat-foot phase, with the knee angle and rate the hip
        //    passing over the fixed ankle produces there.
        struct Candidate {
            var time: Double
            var flexion: Double
            var rate: Double
        }
        let ankleWhenFlat = foot.placement(heelContact: contact.heelWhenFlat, pitch: 0).ankle
        let latest = tuning.latestHeelOffShareOfStance * request.contactTime
        let step = request.contactTime / 200
        var candidates: [Candidate] = []
        var elapsed = rockerTime
        while elapsed <= latest {
            let hip = Vector2(x: -request.landingDistance + pelvis.speed * elapsed, y: pelvis.height(at: request.referenceContactTime + elapsed))
            let offset = ankleWhenFlat - hip
            let reach = offset.length
            if reach >= reachLimit { break }
            let flexion = leg.kneeFlexion(reach: reach)
            let reachRate = -offset.dot(pelvis.velocity(at: request.referenceContactTime + elapsed)) / reach
            let denominator = leg.reachRate(kneeFlexion: flexion)
            if abs(denominator) > 1e-9 {
                candidates.append(Candidate(time: elapsed, flexion: flexion, rate: reachRate / denominator))
            }
            elapsed += step
        }
        guard !candidates.isEmpty else {
            throw SyntheticRunnerError.infeasibleKinematics("the leg is over-extended as soon as the foot is flat; land closer to the hip or with more knee flexion")
        }

        // 4. Prefer the first instant at which the knee is already extending briskly; if the late-stance curve
        //    from there is not performable, try later instants, then earlier ones.
        let preferred = candidates.firstIndex { $0.rate <= -tuning.heelOffExtensionRate } ?? candidates.count - 1
        let order = Array(preferred..<candidates.count) + Array((0..<preferred).reversed())
        var failure: any Error = SyntheticRunnerError.infeasibleKinematics("no heel-off instant gives a performable late stance")
        for index in order {
            let candidate = candidates[index]
            let curve = HermiteSegment(t0: candidate.time, t1: request.contactTime, p0: candidate.flexion, v0: candidate.rate,
                                       p1: toeOffFlexion, v1: tuning.toeOffKneeFlexionVelocity)
            let model = StanceModel(leg: leg, foot: foot, pelvis: pelvis, referenceContactTime: request.referenceContactTime,
                                    contactTime: request.contactTime, landingDistance: request.landingDistance,
                                    strikePitch: request.strikePitch, rockerTime: rockerTime, heelOffTime: candidate.time,
                                    kneeCurve: curve, heelWhenFlat: contact.heelWhenFlat, toePivot: contact.toePivot)
            do {
                try model.validateToeRocker(reachLimit: reachLimit)
                return model
            } catch {
                failure = error
            }
        }
        throw failure
    }

    /// The prescribed late-stance knee curve must be reachable with the toe planted and the heel at or above the ground.
    private func validateToeRocker(reachLimit: Double) throws {
        let samples = 80
        for index in 0...samples {
            let elapsed = heelOffTime + (contactTime - heelOffTime) * Double(index) / Double(samples)
            let flexion = kneeCurve.value(at: elapsed)
            guard flexion > 0.5 * Double.pi / 180, flexion < 140 * Double.pi / 180 else {
                throw SyntheticRunnerError.infeasibleKinematics("the knee would leave 0…140° of flexion late in stance")
            }
            let reach = leg.reach(kneeFlexion: flexion)
            guard reach < reachLimit + 1e-9,
                  let solution = Self.toeRockerPitch(hip: hip(at: elapsed), toe: toePivot, reach: reach, foot: foot) else {
                throw SyntheticRunnerError.infeasibleKinematics("the leg cannot stay on the planted toe through late stance")
            }
            guard solution.pitch <= 1e-6 else {
                throw SyntheticRunnerError.infeasibleKinematics("the heel would have to sink below the ground late in stance")
            }
        }
    }

    private static func centimetres(_ metres: Double) -> String {
        String((metres * 1000).rounded() / 10)
    }
}
