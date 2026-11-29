import Foundation

/// A scripted motion source for the simulator and tests: no sensor, no clock.
///
/// `currentSample()` walks through the script one reading per call and then keeps returning the last one, so a
/// test can say "level for 40 readings, then knocked over". A source made with `init(sample:)` never changes.
public actor FixedMotionSource: MotionSource {
    private let script: [MotionSample]
    private var position = 0
    private var isRunning = false
    /// How many times `start` has been called (tests assert the coordinator started the sensor).
    public private(set) var startCount = 0
    public private(set) var stopCount = 0
    public private(set) var orientation: CaptureOrientation?

    /// The same reading forever. The default is a phone standing level and still.
    public init(sample: MotionSample = .level()) {
        script = [sample]
    }

    /// One reading per `currentSample()` call; the last one repeats. An empty script means "no motion sensor".
    public init(script: [MotionSample]) {
        self.script = script
    }

    public func start(orientation: CaptureOrientation) async {
        isRunning = true
        startCount += 1
        self.orientation = orientation
    }

    public func stop() async {
        isRunning = false
        stopCount += 1
    }

    public func currentSample() async -> MotionSample? {
        guard isRunning, !script.isEmpty else { return nil }
        let sample = script[min(position, script.count - 1)]
        position += 1
        return sample
    }

    /// The whole script at once, then the stream finishes.
    public nonisolated func samples() -> AsyncStream<MotionSample> {
        let script = script
        return AsyncStream { continuation in
            for sample in script { continuation.yield(sample) }
            continuation.finish()
        }
    }
}
