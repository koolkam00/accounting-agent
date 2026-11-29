import Core

/// The cue text for every Focus-eligible pair. One template per (metric, direction); `nil` for pairs that can
/// never be a Focus. Split by view and release across the `CueCatalog+…` files.
enum CueCatalog {
    static func template(for target: FocusTarget) -> CueTemplate? {
        guard FocusCatalog.isEligible(target) else { return nil }
        let above = target.direction == .aboveBand
        switch target.metric {
        case .cadence: return above ? cadenceAbove : cadenceBelow
        case .footLandingDistance: return above ? footLandingAbove : footLandingBelow
        case .shankAngleAtIC: return above ? shankAbove : shankBelow
        case .kneeFlexionAtIC: return above ? kneeAtLandingAbove : kneeAtLandingBelow
        case .peakStanceKneeFlexion: return above ? stanceKneeAbove : stanceKneeBelow
        case .trunkLean: return above ? trunkLeanAbove : trunkLeanBelow
        case .verticalOscillation: return above ? bounceAbove : bounceBelow
        case .verticalRatio: return above ? bounceRatioAbove : bounceRatioBelow
        case .groundContactTime: return above ? contactTimeAbove : contactTimeBelow
        case .dutyFactor: return above ? dutyFactorAbove : dutyFactorBelow
        case .hipExtensionAtTO: return above ? hipExtensionAbove : hipExtensionBelow
        case .elbowRange: return above ? nil : armSwingBelow
        case .symmetryFootLanding: return symmetryFootLanding
        case .symmetryKneeFlexionAtIC: return symmetryKneeAtLanding
        case .symmetryGroundContactTime: return symmetryContactTime
        case .pelvicDropLeft, .pelvicDropRight: return above ? pelvicDropAbove : pelvicDropBelow
        case .kneeFrontalAngleLeft, .kneeFrontalAngleRight: return kneeLine
        case .stepWidth: return above ? stepWidthAbove : stepWidthBelow
        case .footStrikeAngle, .speed, .stepLength, .neckFlexion, .armCrossover,
             .watchCadence, .watchGroundContactTime, .watchVerticalOscillation, .watchStrideLength,
             .watchPower, .watchSpeed, .watchHeartRate:
            return nil
        }
    }

    /// The foot that is on the ground for per-side rear-view metrics.
    static func side(for metric: MetricID) -> BodySide? {
        switch metric {
        case .pelvicDropLeft, .kneeFrontalAngleLeft: .left
        case .pelvicDropRight, .kneeFrontalAngleRight: .right
        default: nil
        }
    }

    /// A sharper first sentence when the value carries an annotation that says more than "outside the band".
    static func observationOverride(for target: FocusTarget, annotations: [MetricAnnotation]) -> String? {
        switch (target.metric, target.direction) {
        case (.trunkLean, .belowBand) where annotations.contains(.backwardLean):
            "Your trunk leans slightly backwards as you run, which is less forward lean than {typical}."
        case (.stepWidth, .belowBand) where annotations.contains(.crossover):
            "Your feet land across your midline, which is a narrower step than {typical}."
        default:
            nil
        }
    }
}
