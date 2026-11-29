import Foundation
#if canImport(CoreVideo)
import CoreVideo
#endif

// Ports: protocols implemented by the kits (real devices) and by TestSupport (simulator, tests).
// They live in Core so TestSupport can provide doubles without depending on the kits.

/// Type-erased platform image (a `CVPixelBuffer` on Apple platforms). Core stays free of CoreVideo in its API.
public final class PlatformImage: @unchecked Sendable {
    public let object: AnyObject

    public init(_ object: AnyObject) {
        self.object = object
    }

    #if canImport(CoreVideo)
    public var pixelBuffer: CVPixelBuffer? {
        CFGetTypeID(object) == CVPixelBufferGetTypeID() ? (object as! CVPixelBuffer) : nil
    }
    #endif
}

public enum FramePayload: Sendable {
    /// Simulator and tests: the ground-truth pose travels with the frame, so no camera or video file is needed.
    case syntheticPose(PoseFrame)
    /// Real camera or decoded movie frame.
    case image(PlatformImage)
}

public struct VideoFrame: Sendable {
    public let index: Int
    /// Seconds from the start of the clip.
    public let timestamp: TimeInterval
    /// Upright size in pixels.
    public let size: PixelSize
    public let payload: FramePayload

    public init(index: Int, timestamp: TimeInterval, size: PixelSize, payload: FramePayload) {
        self.index = index
        self.timestamp = timestamp
        self.size = size
        self.payload = payload
    }
}

public struct FrameSourceDescription: Sendable, Equatable {
    public var nominalFPS: Double
    public var size: PixelSize
    /// `nil` for a live source.
    public var durationSeconds: TimeInterval?
    public var isLive: Bool

    public init(nominalFPS: Double, size: PixelSize, durationSeconds: TimeInterval?, isLive: Bool) {
        self.nominalFPS = nominalFPS
        self.size = size
        self.durationSeconds = durationSeconds
        self.isLive = isLive
    }
}

/// A stream of video frames: the live camera, a recorded clip, or a synthetic feeder.
public protocol FrameSource: Sendable {
    func describe() async throws -> FrameSourceDescription
    /// Frames in timestamp order. Finishing the stream ends the clip; cancelling the consumer stops the source.
    func frames() -> AsyncThrowingStream<VideoFrame, any Error>
}

/// Finds body keypoints in one frame. On device: Vision. In the simulator: reads the synthetic payload.
/// Implementations must not touch the network.
public protocol PoseProvider: Sendable {
    /// Identifier recorded in `AnalysisVersion.poseModel`.
    var modelIdentifier: String { get }
    /// Every person found in the frame, possibly none. Choosing and following the runner is PoseKit's job, not the
    /// provider's. Keypoints are in upright image pixels (see `Vector2`); each returned `PoseFrame` carries the
    /// frame's index and timestamp.
    func poses(in frame: VideoFrame) async throws -> [PoseFrame]
}

/// Adds the six FootPose keypoints (L/R heel, big toe, small toe). The MVP ships a stub that is never available.
public protocol FootKeypointProvider: Sendable {
    var isAvailable: Bool { get }
    var modelIdentifier: String? { get }
    /// Returns only foot joints. Empty when unavailable.
    func footKeypoints(in frame: VideoFrame, body: PoseFrame) async throws -> [JointName: Keypoint]
}

/// Read-only access to running workouts. On device: HealthKit. In the simulator: fixture JSON.
/// There is deliberately no write API.
public protocol HealthDataSource: Sendable {
    /// False where Health data does not exist (e.g. some iPads) or the user has no data source.
    var isAvailable: Bool { get }
    /// Asks for read access to the types Formline uses. Never requests write access.
    func requestReadAccess() async throws
    func runningWorkouts(from start: Date, to end: Date) async throws -> [WorkoutSummary]
    /// Samples for one Watch metric (W1–W6) across a workout, ascending in time. Empty when the metric was not recorded.
    func samples(for metric: MetricID, in workout: WorkoutSummary) async throws -> [TimedSample]
    /// Grade as a fraction (0.02 = 2 % uphill) from the workout route. Empty when there is no route.
    /// Location itself never leaves the data source.
    func gradeSamples(in workout: WorkoutSummary) async throws -> [TimedSample]
}
