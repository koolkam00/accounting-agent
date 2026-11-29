import Core
import Foundation

/// Gait analysis of one clip (spec §4.6, §4.1): passes, bone-length check, gait events, steps, scale and speed.
///
/// It never refuses. A clip it can make nothing of comes back with zero steps; deciding whether that is enough
/// to report is AnalysisKit's job.
public struct GaitAnalyzer: Sendable {
    /// Bump whenever a change here can move an event, a step or the scale (recorded in `AnalysisVersion.gait`).
    public static let algorithmVersion: Int = 1

    public let configuration: GaitConfiguration
    public let scaleEstimator: ScaleEstimator

    public init(configuration: GaitConfiguration = .init()) {
        self.configuration = configuration
        scaleEstimator = ScaleEstimator(configuration: configuration)
    }

    /// For injecting the flagged scale sources (reference object, LiDAR) once they exist.
    public init(configuration: GaitConfiguration, scaleEstimator: ScaleEstimator) {
        self.configuration = configuration
        self.scaleEstimator = scaleEstimator
    }

    public func analyze(_ input: GaitInput) -> GaitAnalysis {
        let track = input.track
        let capture = input.capture
        let axes = GravityAxes(gravityDown: capture.gravityDown)

        // 1. Passes, and the bone-length check inside each.
        let spans = PassSegmenter(configuration: configuration).spans(track: track, environment: capture.environment, axes: axes)
        let checker = BoneLengthChecker(tolerance: configuration.boneLengthTolerance, minimumSampleConfidence: configuration.minimumSampleConfidence)
        let describer = PassDescriber(configuration: configuration)
        var descriptions: [PassDescription] = []
        var rejected = Set<Int>()
        for (index, span) in spans.enumerated() {
            let bones = checker.check(frames: track.frames, span: span)
            rejected.formUnion(bones.rejectedFrameIndices)
            descriptions.append(describer.describe(index: index, span: span, track: track, capture: capture, axes: axes, bones: bones))
        }
        let passes = descriptions.map(\.pass)

        // 2. Scale.
        let legLengthPixels = Stats.median(descriptions.compactMap(\.preferredLegLengthPixels))
        let scale = scaleEstimator.estimate(ScaleContext(capture: capture, profile: input.profile, runningLegLengthPixels: legLengthPixels),
                                            flags: input.flags)

        // 3. Events and steps (side view only; rear-view events arrive with the v1.1 pass).
        let usesFootKeypoints = Self.usesFootKeypoints(track: track, spans: spans, flags: input.flags, configuration: configuration)
        var contacts: [FootContact] = []
        if capture.view == .side {
            let detector = PassEventDetector(configuration: configuration, usesFootKeypoints: usesFootKeypoints)
            let belt = BeltSpeedResolver(disagreementTolerance: configuration.beltSpeedDisagreementTolerance)
            for description in descriptions {
                guard let legLength = description.preferredLegLengthPixels ?? legLengthPixels else { continue }
                var kinematics: PassKinematics?
                switch capture.environment {
                case .outdoor:
                    if let hipVelocity = description.hipVelocity {
                        kinematics = PassKinematics(pass: description.pass, runningSpeedPixelsPerSecond: abs(hipVelocity),
                                                    legLengthPixels: legLength, groundForwardVelocity: 0)
                    }
                case .treadmill:
                    if let beltSpeed = belt.pixelsPerSecond(entered: capture.treadmillBeltSpeedMetersPerSecond, scale: scale,
                                                            observed: description.plantedFootVelocity) {
                        kinematics = PassKinematics(pass: description.pass, runningSpeedPixelsPerSecond: beltSpeed,
                                                    legLengthPixels: legLength, groundForwardVelocity: -beltSpeed)
                    }
                }
                guard let kinematics else { continue }
                contacts.append(contentsOf: detector.contacts(track: track, rejected: rejected, axes: axes, kinematics: kinematics))
            }
        }
        let steps = StepBuilder(configuration: configuration).steps(contacts: contacts, passes: passes, frames: track.frames,
                                                                   rejectedFrames: rejected, imageWidth: track.imageSize.width)
        var events: [GaitEvent] = []
        for step in steps {
            events.append(step.initialContact)
            if let toeOff = step.toeOff { events.append(toeOff) }
        }
        events.sort { ($0.time, $0.side.rawValue, $0.kind.rawValue) < ($1.time, $1.side.rawValue, $1.kind.rawValue) }

        // 4. Speed.
        let speed = SpeedEstimator().estimate(environment: capture.environment, enteredBeltSpeed: capture.treadmillBeltSpeedMetersPerSecond,
                                              hipSpeedsPixelsPerSecond: descriptions.compactMap { $0.hipVelocity.map { abs($0) } }, scale: scale)

        return GaitAnalysis(events: events, steps: steps, passes: passes, scale: scale, speedMetersPerSecond: speed.metersPerSecond,
                            speedSource: speed.source, legLengthPixels: legLengthPixels, rejectedFrameIndices: rejected.sorted(),
                            usedFootKeypoints: usesFootKeypoints && capture.view == .side)
    }

    /// Heel/toe keypoints drive the events only when flag `footPose` is on, the track says it carries them, and
    /// they are actually there for most ankles; otherwise the ankle fallback is used for the whole clip.
    static func usesFootKeypoints(track: PoseTrack, spans: [ClosedRange<Int>], flags: FeatureFlags, configuration: GaitConfiguration) -> Bool {
        guard flags.isEnabled(.footPose), track.hasFootKeypoints else { return false }
        var ankles = 0
        var feet = 0
        for span in spans {
            for index in span {
                let frame = track.frames[index]
                for side in BodySide.allCases where frame.joints[.ankle(side)] != nil {
                    ankles += 1
                    if frame.joints[.heel(side)] != nil, frame.joints[.bigToe(side)] != nil { feet += 1 }
                }
            }
        }
        return ankles > 0 && Double(feet) >= configuration.minimumFootKeypointCoverage * Double(ankles)
    }
}
