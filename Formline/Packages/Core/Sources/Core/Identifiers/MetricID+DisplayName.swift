import Foundation

extension MetricID {
    /// Short user-facing name. Plain words, no jargon the runner has not been shown.
    public var displayName: String {
        switch self {
        case .cadence: "Cadence"
        case .footLandingDistance: "Foot landing distance"
        case .shankAngleAtIC: "Shin angle at landing"
        case .kneeFlexionAtIC: "Knee bend at landing"
        case .peakStanceKneeFlexion: "Deepest knee bend on the ground"
        case .trunkLean: "Trunk lean"
        case .verticalOscillation: "Bounce"
        case .verticalRatio: "Bounce per step"
        case .groundContactTime: "Ground contact time"
        case .dutyFactor: "Share of stride on the ground"
        case .footStrikeAngle: "Foot strike"
        case .hipExtensionAtTO: "Hip extension at push-off"
        case .speed: "Speed"
        case .stepLength: "Step length"
        case .neckFlexion: "Head position"
        case .elbowRange: "Arm swing range"
        case .symmetryFootLanding: "Left/right difference: foot landing"
        case .symmetryKneeFlexionAtIC: "Left/right difference: knee bend at landing"
        case .symmetryGroundContactTime: "Left/right difference: contact time"
        case .pelvicDropLeft: "Hip drop, left foot down"
        case .pelvicDropRight: "Hip drop, right foot down"
        case .kneeFrontalAngleLeft: "Left knee line"
        case .kneeFrontalAngleRight: "Right knee line"
        case .stepWidth: "Step width"
        case .armCrossover: "Arm crossover"
        case .watchCadence: "Cadence (Watch)"
        case .watchGroundContactTime: "Contact time (Watch)"
        case .watchVerticalOscillation: "Bounce (Watch)"
        case .watchStrideLength: "Stride length (Watch)"
        case .watchPower: "Running power (Watch)"
        case .watchSpeed: "Speed (Watch)"
        case .watchHeartRate: "Heart rate (Watch)"
        }
    }

    /// Unit suffix for display in metric units, e.g. "spm". Imperial conversion happens in the formatters.
    public var unitSymbol: String {
        switch unit {
        case .stepsPerMinute: "spm"
        case .percentLegLength: "% leg length"
        case .centimeters: "cm"
        case .degrees: "°"
        case .milliseconds: "ms"
        case .percent: "%"
        case .metersPerSecond: "m/s"
        case .watts: "W"
        case .beatsPerMinute: "bpm"
        }
    }
}
