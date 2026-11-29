import Foundation

/// Where gravity and steadiness come from: CoreMotion on a device (`CoreMotionSource`), a fixed script in the
/// simulator and in tests (`FixedMotionSource`).
public protocol MotionSource: Sendable {
    /// Starts the sensor for a capture filmed in `orientation`. Safe to call again.
    func start(orientation: CaptureOrientation) async
    /// Stops the sensor and finishes every stream handed out by `samples()`.
    func stop() async
    /// The most recent reading; `nil` until the first one arrives or when the device has no motion sensor.
    func currentSample() async -> MotionSample?
    /// Every reading from now on, for a live level indicator. Each call returns an independent stream.
    func samples() -> AsyncStream<MotionSample>
}
