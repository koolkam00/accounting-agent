import Core
import Foundation

/// Rigid segment lengths of the synthetic runner, in metres, from anthropometric ratios of standing height
/// (Drillis & Contini as tabulated by Winter, *Biomechanics and Motor Control of Human Movement*).
///
/// Two deliberate departures from anatomy, both recorded in the TestSupport assumptions file:
/// - **Leg length** for %LL is floor→hip while standing (`thigh + shank + ankleHeight`), and equals
///   `RunnerProfile.legLengthCm` (override, or 0.53 × height).
/// - **Nose height** is placed so that the standing ankle→nose distance is exactly `0.94 × height`, the relation
///   the spec's scale formula assumes ("pixel height = ankle→nose + 0.06 × height"). A scale estimate made that
///   way from the synthetic standing pose is therefore exact.
struct BodyDimensions: Sendable, Equatable {
    static let thighRatio = 0.245
    static let shankRatio = 0.246
    static let ankleHeightRatio = 0.039
    static let footLengthRatio = 0.152
    /// Ankle joint forward of the heel point, as a share of foot length.
    static let ankleForwardShareOfFoot = 0.26
    static let smallToeShareOfFoot = 0.88
    static let trunkRatio = 0.288
    static let neckBaseRatio = 0.03
    static let noseForwardRatio = 0.055
    static let upperArmRatio = 0.186
    static let forearmRatio = 0.146
    static let hipWidthRatio = 0.191
    static let shoulderWidthRatio = 0.259
    /// Spec §4.1 scale formula: standing ankle→nose distance as a share of height.
    static let ankleToNoseShareOfHeight = 0.94

    let height: Double
    let thigh: Double
    let shank: Double
    let ankleHeight: Double
    let footLength: Double
    let ankleForwardOfHeel: Double
    let smallToeAlongFoot: Double
    let trunk: Double
    let neckBase: Double
    /// Nose relative to the neck base, in the head frame (forward, up).
    let noseOffset: Vector2
    let eyeOffset: Vector2
    let earOffset: Vector2
    let upperArm: Double
    let forearm: Double
    let hipHalfWidth: Double
    let shoulderHalfWidth: Double
    let eyeHalfSeparation: Double
    let earHalfSeparation: Double
    let footHalfWidth: Double

    /// - Parameters:
    ///   - height: standing height in metres.
    ///   - legLengthOverride: floor→hip length in metres; `nil` uses `0.53 × height`.
    init(height: Double, legLengthOverride: Double?) {
        self.height = height
        ankleHeight = Self.ankleHeightRatio * height
        let legLength = legLengthOverride ?? RunnerProfile.legLengthToHeightRatio * height
        let segments = max(legLength - ankleHeight, 0.01)
        let thighShare = Self.thighRatio / (Self.thighRatio + Self.shankRatio)
        thigh = segments * thighShare
        shank = segments * (1 - thighShare)
        footLength = Self.footLengthRatio * height
        ankleForwardOfHeel = Self.ankleForwardShareOfFoot * footLength
        smallToeAlongFoot = Self.smallToeShareOfFoot * footLength
        trunk = Self.trunkRatio * height
        neckBase = Self.neckBaseRatio * height
        upperArm = Self.upperArmRatio * height
        forearm = Self.forearmRatio * height
        hipHalfWidth = Self.hipWidthRatio * height / 2
        shoulderHalfWidth = Self.shoulderWidthRatio * height / 2
        eyeHalfSeparation = 0.018 * height
        earHalfSeparation = 0.040 * height
        footHalfWidth = 0.022 * height

        // Standing: hip is directly above the ankle, trunk and head upright. Solve the nose height so that the
        // Euclidean ankle→nose distance is exactly 0.94 × height.
        let forward = Self.noseForwardRatio * height
        let target = Self.ankleToNoseShareOfHeight * height
        let vertical = (target * target - forward * forward).squareRoot()
        let neckBaseHeightAboveAnkle = thigh + shank + trunk + neckBase
        let up = vertical - neckBaseHeightAboveAnkle
        noseOffset = Vector2(x: forward, y: up)
        eyeOffset = Vector2(x: 0.040 * height, y: up + 0.020 * height)
        earOffset = Vector2(x: -0.035 * height, y: up + 0.010 * height)
    }

    /// Floor→hip while standing; the "leg length" of %LL metrics.
    var legLength: Double { thigh + shank + ankleHeight }
    var leg: LegGeometry { LegGeometry(thigh: thigh, shank: shank) }

    func foot(heelKeypointLift: Double) -> FootGeometry {
        FootGeometry(length: footLength, ankleForward: ankleForwardOfHeel, ankleHeight: ankleHeight,
                     smallToeAlong: smallToeAlongFoot, heelKeypointLift: heelKeypointLift)
    }
}
