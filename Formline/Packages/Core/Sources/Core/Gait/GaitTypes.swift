import Foundation

public enum GaitEventKind: String, Codable, Sendable, CaseIterable {
    /// IC
    case initialContact
    /// TO
    case toeOff
}

public struct GaitEvent: Codable, Sendable, Equatable, Hashable {
    public var kind: GaitEventKind
    public var side: BodySide
    /// Index into `PoseTrack.frames` of the frame nearest the event.
    public var frameIndex: Int
    /// Seconds from clip start. May be interpolated between frames.
    public var time: TimeInterval
    /// Lowest confidence of the keypoints that decided this event (0…1).
    public var keypointConfidence: Double

    public init(kind: GaitEventKind, side: BodySide, frameIndex: Int, time: TimeInterval, keypointConfidence: Double) {
        self.kind = kind
        self.side = side
        self.frameIndex = frameIndex
        self.time = time
        self.keypointConfidence = keypointConfidence
    }
}

public enum StepRejection: String, Codable, Sendable, CaseIterable {
    /// Critical-frame keypoint confidence < 0.3.
    case lowKeypointConfidence
    /// Foot outside the central 70 % of the frame width.
    case outsideCentralFrame
    /// Thigh or shank length off by > 12 % from the track median at the critical frames.
    case boneLengthInconsistent
    /// No toe-off found for this contact.
    case incompleteStance
    /// Contact or step time outside plausible running limits.
    case implausibleTiming
}

/// One foot contact: IC of `side`, its TO, and the next contacts that close the step and the stride.
public struct Step: Codable, Sendable, Equatable, Identifiable {
    public var index: Int
    /// Index into `GaitAnalysis.passes` of the pass this contact belongs to.
    public var passIndex: Int
    public var side: BodySide
    /// Side view: true for the leg facing the camera in this step's pass.
    /// Far-leg steps count for cadence and timing only, never angles.
    public var isNearSide: Bool
    public var initialContact: GaitEvent
    public var toeOff: GaitEvent?
    /// Next IC of the other foot (closes the step).
    public var nextContralateralContact: GaitEvent?
    /// Next IC of the same foot (closes the stride).
    public var nextIpsilateralContact: GaitEvent?
    /// `nil` when the step is valid.
    public var rejection: StepRejection?

    public init(index: Int, passIndex: Int = 0, side: BodySide, isNearSide: Bool, initialContact: GaitEvent, toeOff: GaitEvent? = nil,
                nextContralateralContact: GaitEvent? = nil, nextIpsilateralContact: GaitEvent? = nil, rejection: StepRejection? = nil) {
        self.index = index
        self.passIndex = passIndex
        self.side = side
        self.isNearSide = isNearSide
        self.initialContact = initialContact
        self.toeOff = toeOff
        self.nextContralateralContact = nextContralateralContact
        self.nextIpsilateralContact = nextIpsilateralContact
        self.rejection = rejection
    }

    public var id: Int { index }
    public var isValid: Bool { rejection == nil }
    /// TO − IC in seconds.
    public var contactTime: TimeInterval? { toeOff.map { $0.time - initialContact.time } }
    public var stepTime: TimeInterval? { nextContralateralContact.map { $0.time - initialContact.time } }
    public var strideTime: TimeInterval? { nextIpsilateralContact.map { $0.time - initialContact.time } }
}

/// One continuous stretch of the runner in frame. A treadmill clip is a single pass. Outdoors the runner passes
/// the camera one or more times; each pass has its own travel direction and therefore its own near side.
/// Steps and events never span two passes.
public struct RunPass: Codable, Sendable, Equatable, Identifiable {
    public var index: Int
    /// Indices into `PoseTrack.frames`, inclusive.
    public var firstFrameIndex: Int
    public var lastFrameIndex: Int
    public var direction: TravelDirection
    /// Side view: the body side facing the camera during this pass. `nil` for the rear view.
    public var nearSide: BodySide?

    public init(index: Int, firstFrameIndex: Int, lastFrameIndex: Int, direction: TravelDirection, nearSide: BodySide?) {
        self.index = index
        self.firstFrameIndex = firstFrameIndex
        self.lastFrameIndex = lastFrameIndex
        self.direction = direction
        self.nearSide = nearSide
    }

    public var id: Int { index }
    public func contains(frameIndex: Int) -> Bool { frameIndex >= firstFrameIndex && frameIndex <= lastFrameIndex }
}

/// How pixels were converted to metres, in spec priority order.
public enum ScaleMethod: String, Codable, Sendable, CaseIterable {
    /// [v2] treadmill belt calibration or a known object.
    case referenceObject
    /// User height vs standing pixel height from calibration, corrected by the leg-length ratio.
    case standingHeight
    /// Flag `lidarScale`.
    case lidar
    /// No calibration: leg segments in the clip vs the runner's leg length. Always adds `.scaleUncertain`.
    case legLengthFallback
}

public struct ScaleEstimate: Codable, Sendable, Equatable {
    public var metersPerPixel: Double
    public var method: ScaleMethod
    /// Relative 1-sigma uncertainty (0.05 = ±5 %).
    public var relativeUncertainty: Double

    public init(metersPerPixel: Double, method: ScaleMethod, relativeUncertainty: Double) {
        self.metersPerPixel = metersPerPixel
        self.method = method
        self.relativeUncertainty = relativeUncertainty
    }
}

public enum SpeedSource: String, Codable, Sendable, CaseIterable {
    /// Belt speed entered by the runner.
    case treadmillEntered
    /// hipMid travel ÷ time, scaled.
    case overgroundTracked
}

/// Output of GaitKit for one clip.
public struct GaitAnalysis: Codable, Sendable, Equatable {
    public var events: [GaitEvent]
    public var steps: [Step]
    /// Every pass of the runner through the frame, in time order. Use `passes[step.passIndex]` for a step's
    /// direction and near side.
    public var passes: [RunPass]
    public var scale: ScaleEstimate?
    public var speedMetersPerSecond: Double?
    public var speedSource: SpeedSource?
    /// Median thigh + shank length of the near leg across the clip, pixels.
    public var legLengthPixels: Double?
    /// Indices into `PoseTrack.frames` rejected by the bone-length consistency check (§4.6.6), ascending.
    /// Rejected frames keep their place in the track so indices stay stable; they are never used for events or angles.
    public var rejectedFrameIndices: [Int]
    /// True when heel/toe keypoints drove event detection; false means the ankle fallback was used.
    public var usedFootKeypoints: Bool

    public init(events: [GaitEvent], steps: [Step], passes: [RunPass] = [],
                scale: ScaleEstimate? = nil, speedMetersPerSecond: Double? = nil, speedSource: SpeedSource? = nil,
                legLengthPixels: Double? = nil, rejectedFrameIndices: [Int] = [], usedFootKeypoints: Bool = false) {
        self.events = events
        self.steps = steps
        self.passes = passes
        self.scale = scale
        self.speedMetersPerSecond = speedMetersPerSecond
        self.speedSource = speedSource
        self.legLengthPixels = legLengthPixels
        self.rejectedFrameIndices = rejectedFrameIndices
        self.usedFootKeypoints = usedFootKeypoints
    }

    public var rejectedFrameCount: Int { rejectedFrameIndices.count }
    /// The near side when every pass agrees (always the case on a treadmill); `nil` when passes differ or none exist.
    public var nearSide: BodySide? {
        let sides = Set(passes.compactMap(\.nearSide))
        return sides.count == 1 ? sides.first : nil
    }
    /// The travel direction when every pass agrees; `nil` otherwise.
    public var travelDirection: TravelDirection? {
        let directions = Set(passes.map(\.direction))
        return directions.count == 1 ? directions.first : nil
    }
    public func pass(for step: Step) -> RunPass? { passes.first { $0.index == step.passIndex } }
    public var validSteps: [Step] { steps.filter(\.isValid) }
    public var validNearSideSteps: [Step] { steps.filter { $0.isValid && $0.isNearSide } }
    public var initialContacts: [GaitEvent] { events.filter { $0.kind == .initialContact } }
}
