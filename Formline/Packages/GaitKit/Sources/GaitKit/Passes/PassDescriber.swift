import Core
import Foundation

/// A pass plus the measurements made while describing it.
struct PassDescription: Sendable, Equatable {
    var pass: RunPass
    /// Horizontal hip velocity in pixels per second, positive towards image-right.
    var hipVelocity: Double?
    /// Treadmill: horizontal velocity of the planted feet (the belt), positive towards image-right.
    var plantedFootVelocity: Double?
    /// Thigh + shank per side, pixels.
    var legLengthPixels: [BodySide: Double]
    /// True when the near side came from the geometric prior because the confidences were a near-tie.
    var nearSideFromGeometricPrior: Bool

    /// The near leg's length, or the other leg's when the near leg was never measurable.
    var preferredLegLengthPixels: Double? {
        if let near = pass.nearSide, let length = legLengthPixels[near] { return length }
        return legLengthPixels[.right] ?? legLengthPixels[.left]
    }
}

/// Works out a pass's direction and near side.
///
/// - Outdoor direction: the sign of the hips' horizontal displacement (robust line fit).
/// - Treadmill direction is the FACING direction, read from the motion itself: a planted foot rides the belt
///   backward, so the runner faces against the planted feet's velocity.
/// - Near side: spec §4.6.5 (see `NearSideSelector`). The rear view has no near side.
struct PassDescriber: Sendable {
    let configuration: GaitConfiguration

    func describe(index: Int, span: ClosedRange<Int>, track: PoseTrack, capture: CaptureMetadata, axes: GravityAxes,
                  bones: BoneLengthChecker.Report) -> PassDescription {
        let frames = track.frames
        let rejected = Set(bones.rejectedFrameIndices)
        let selector = NearSideSelector(tieMargin: configuration.nearSideConfidenceTieMargin)
        let hipVelocity = HipTravel.horizontalVelocity(frames: frames, span: span, excluding: rejected, axes: axes,
                                                       minimumConfidence: configuration.minimumSampleConfidence)
        var plantedVelocity: Double?
        if capture.environment == .treadmill, let timeline = PassTimeline(frames: frames[span], nominalFPS: track.nominalFPS) {
            let sampler = JointSampler(frames: frames, span: span, rejected: rejected, minimumConfidence: configuration.minimumSampleConfidence)
            plantedVelocity = PlantedFootObserver(configuration: configuration).plantedVelocity(sampler: sampler, axes: axes, timeline: timeline)
        }

        var direction: TravelDirection?
        switch capture.environment {
        case .outdoor:
            if let hipVelocity, hipVelocity != 0 { direction = hipVelocity > 0 ? .leftToRight : .rightToLeft }
        case .treadmill:
            if let plantedVelocity, plantedVelocity != 0 { direction = plantedVelocity < 0 ? .leftToRight : .rightToLeft }
        }
        // No usable motion: fall back on which side the confidences say is facing the camera.
        let resolved = direction ?? (selector.confidentSide(frames: frames, span: span) == .left ? .rightToLeft : .leftToRight)

        var nearSide: BodySide?
        var usedPrior = false
        if capture.view == .side {
            let choice = selector.nearSide(frames: frames, span: span, direction: resolved)
            nearSide = choice.side
            usedPrior = choice.usedGeometricPrior
        }
        let pass = RunPass(index: index, firstFrameIndex: span.lowerBound, lastFrameIndex: span.upperBound, direction: resolved, nearSide: nearSide)
        return PassDescription(pass: pass, hipVelocity: hipVelocity, plantedFootVelocity: plantedVelocity,
                               legLengthPixels: bones.legLengthPixels, nearSideFromGeometricPrior: usedPrior)
    }
}
