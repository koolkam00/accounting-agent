#if os(iOS)
import Core
import CoreMotion
import Foundation

/// Gravity and steadiness from CoreMotion's device motion.
///
/// The only decisions here are made by pure, tested types: `GravityMapper` turns the device-frame gravity vector
/// into the image-space vertical for the capture orientation (the table is in its documentation), and
/// `SteadinessTracker` turns the gyroscope's rotation rate into a 0…1 score.
///
/// Apple recommends a single `CMMotionManager` per app: create one `CoreMotionSource` and share it.
public final class CoreMotionSource: MotionSource, @unchecked Sendable {
    /// Readings per second.
    public static let defaultUpdateRate = 30.0

    // @unchecked Sendable: `state` is guarded by `lock`; the motion manager is only started and stopped from
    // `start`/`stop`, and its handler runs on the private serial `queue`.
    private let manager = CMMotionManager()
    private let queue = OperationQueue()
    private let updateInterval: TimeInterval
    private let lock = NSLock()
    private var state = State()

    private struct State {
        var orientation = CaptureOrientation.landscapeRight
        var tracker = SteadinessTracker()
        var latest: MotionSample?
        var continuations: [UUID: AsyncStream<MotionSample>.Continuation] = [:]
    }

    public init(updateRate: Double = CoreMotionSource.defaultUpdateRate) {
        updateInterval = updateRate > 0 ? 1 / updateRate : 1 / Self.defaultUpdateRate
        queue.maxConcurrentOperationCount = 1
        queue.name = "app.formline.capture.motion"
    }

    /// False on hardware with no gyroscope; `currentSample()` then stays `nil`.
    public var isAvailable: Bool { manager.isDeviceMotionAvailable }

    public func start(orientation: CaptureOrientation) async {
        withState { state in
            state.orientation = orientation
            state.tracker.reset()
            state.latest = nil
        }
        guard manager.isDeviceMotionAvailable else { return }
        manager.stopDeviceMotionUpdates()
        manager.deviceMotionUpdateInterval = updateInterval
        manager.startDeviceMotionUpdates(to: queue) { [weak self] motion, _ in
            guard let self, let motion else { return }
            let rate = motion.rotationRate
            self.record(gravity: DeviceGravity(x: motion.gravity.x, y: motion.gravity.y, z: motion.gravity.z),
                        rotationRate: (rate.x * rate.x + rate.y * rate.y + rate.z * rate.z).squareRoot(),
                        timestamp: motion.timestamp)
        }
    }

    public func stop() async {
        manager.stopDeviceMotionUpdates()
        let finished = withState { state -> [AsyncStream<MotionSample>.Continuation] in
            let all = Array(state.continuations.values)
            state.continuations = [:]
            state.latest = nil
            return all
        }
        for continuation in finished { continuation.finish() }
    }

    public func currentSample() async -> MotionSample? {
        withState { $0.latest }
    }

    public func samples() -> AsyncStream<MotionSample> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<MotionSample>.makeStream(bufferingPolicy: .bufferingNewest(1))
        withState { $0.continuations[id] = continuation }
        continuation.onTermination = { [weak self] _ in
            self?.withState { $0.continuations[id] = nil }
        }
        return stream
    }

    /// One reading from the sensor: map it, score it, publish it.
    private func record(gravity: DeviceGravity, rotationRate: Double, timestamp: TimeInterval) {
        let (sample, listeners) = withState { state -> (MotionSample, [AsyncStream<MotionSample>.Continuation]) in
            let steadiness = state.tracker.add(rotationRate: rotationRate, at: timestamp)
            let sample = MotionSample(timestamp: timestamp, gravity: gravity, orientation: state.orientation, steadiness: steadiness)
            state.latest = sample
            return (sample, Array(state.continuations.values))
        }
        for listener in listeners { listener.yield(sample) }
    }

    @discardableResult
    private func withState<T>(_ body: (inout State) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(&state)
    }
}
#endif
