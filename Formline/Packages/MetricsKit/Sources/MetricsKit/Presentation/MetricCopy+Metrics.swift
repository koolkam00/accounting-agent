import Core
import Foundation

extension MetricCopy {
    /// One or two plain sentences saying what the number is.
    public static func plainExplanation(for metric: MetricID) -> String {
        switch metric {
        case .cadence:
            "How many steps you take each minute. It rises with speed, so it is compared with runners at your pace, not with one fixed number."
        case .footLandingDistance:
            "How far ahead of your hips your foot touches down, as a share of your leg length. Landing far ahead is often called overstriding."
        case .shankAngleAtIC:
            "The tilt of your shin as your foot lands. A positive number means the ankle is ahead of the knee, reaching forward."
        case .kneeFlexionAtIC:
            "How bent your knee is at the moment your foot lands."
        case .peakStanceKneeFlexion:
            "The deepest your knee bends while that foot is on the ground."
        case .trunkLean:
            "How far your upper body tilts forward from upright while a foot is on the ground. A negative number means leaning back."
        case .verticalOscillation:
            "How much your hips rise and fall with each step."
        case .verticalRatio:
            "Bounce compared with step length: how much of each step goes up rather than forward."
        case .groundContactTime:
            "How long each foot stays on the ground. It gets shorter as you run faster, so it is compared with runners at your pace."
        case .dutyFactor:
            "The share of each stride that a foot spends on the ground."
        case .footStrikeAngle:
            "The angle of your foot against the ground as it lands: heel first, flat, or forefoot first. No pattern is the correct one."
        case .hipExtensionAtTO:
            "How far your thigh reaches behind you as your foot leaves the ground."
        case .speed:
            "How fast you were running in this clip. On a treadmill it is the belt speed you entered."
        case .stepLength:
            "The distance one step covers: speed divided by cadence."
        case .neckFlexion:
            "How far your head tilts forward. An observation, not a score."
        case .elbowRange:
            "How much your elbow opens and closes through a stride. An observation, not a score."
        case .symmetryFootLanding:
            "The difference between left and right in how far ahead the foot lands. Small differences are common."
        case .symmetryKneeFlexionAtIC:
            "The difference between left and right in knee bend at landing. Small differences are common."
        case .symmetryGroundContactTime:
            "The difference between left and right in time on the ground. Small differences are common."
        case .pelvicDropLeft:
            "How much the right side of your pelvis dips while your left foot is on the ground, seen from behind."
        case .pelvicDropRight:
            "How much the left side of your pelvis dips while your right foot is on the ground, seen from behind."
        case .kneeFrontalAngleLeft:
            "The line from hip to knee to ankle of your left leg in the middle of the step, seen from behind."
        case .kneeFrontalAngleRight:
            "The line from hip to knee to ankle of your right leg in the middle of the step, seen from behind."
        case .stepWidth:
            "How far to the side of your body's line each foot lands. A negative number means the foot crosses the midline."
        case .armCrossover:
            "How far your hands swing across your body, seen from behind. An observation, not a score."
        case .watchCadence:
            "Steps per minute across the whole run, from the steps your Apple Watch counted."
        case .watchGroundContactTime:
            "Time each foot spends on the ground across the whole run, as recorded by your Apple Watch."
        case .watchVerticalOscillation:
            "How much your body rises and falls across the whole run, as recorded by your Apple Watch."
        case .watchStrideLength:
            "The distance of one full stride across the whole run, as recorded by your Apple Watch."
        case .watchPower:
            "Running power across the whole run, as estimated by your Apple Watch."
        case .watchSpeed:
            "Your speed across the whole run, as recorded by your Apple Watch."
        case .watchHeartRate:
            "Your heart rate across the whole run, as recorded by your Apple Watch."
        }
    }

    /// What a value outside its band looks like, in words. `nil` for metrics that are never judged.
    public static func focusHeadline(for metric: MetricID, direction: FocusDirection) -> String? {
        let above = direction == .aboveBand
        switch metric {
        case .cadence: return above ? "Quicker steps than usual for your pace" : "Slower steps than usual for your pace"
        case .footLandingDistance: return above ? "Landing well ahead of your hips" : "Landing very close under your hips"
        case .shankAngleAtIC: return above ? "Shin reaching forward at landing" : "Shin angled back at landing"
        case .kneeFlexionAtIC: return above ? "A deeply bent knee at landing" : "A nearly straight knee at landing"
        case .peakStanceKneeFlexion: return above ? "A deep knee bend on the ground" : "A shallow knee bend on the ground"
        case .trunkLean: return above ? "A strong forward lean" : "An upright or backward-leaning trunk"
        case .verticalOscillation, .verticalRatio: return above ? "More bounce than usual" : "Less bounce than usual"
        case .groundContactTime, .dutyFactor: return above ? "Longer on the ground than usual for your pace" : "Shorter on the ground than usual for your pace"
        case .hipExtensionAtTO: return above ? "A long reach behind at push-off" : "A short reach behind at push-off"
        case .elbowRange: return "A small arm swing"
        case .pelvicDropLeft, .pelvicDropRight: return above ? "More hip drop than usual" : "Less hip drop than usual"
        case .symmetryFootLanding, .symmetryKneeFlexionAtIC, .symmetryGroundContactTime: return "A left/right difference"
        default: return nil
        }
    }

    /// One line per annotation.
    public static func text(for annotation: MetricAnnotation) -> String {
        switch annotation {
        case .footStrike(let pattern): label(for: pattern)
        case .estimatePlusMinus(let amount): "Estimate ±\(NumberText.fixed(amount, decimals: 0)) ms"
        case .ankleFallback: "Measured from the ankle, without heel and toe points"
        case .flaggedOverstride: "Landing well ahead of your hips"
        case .reaching: "Shin reaching forward at landing"
        case .stiffLanding: "Nearly straight knee at landing"
        case .backwardLean: "Leaning back"
        case .crossover: "Foot crossing the midline"
        case .defaultSpeedBand: "Speed unknown: compared with the range for an easy pace"
        }
    }
}
