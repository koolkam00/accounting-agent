import Foundation

/// Steadies the "all blocking checks pass" verdict in both directions.
///
/// - **Becoming ready** takes `holdSeconds` of passing without a real break, so one lucky frame cannot start the
///   calibration.
/// - **Losing readiness** takes a failure that lasts `graceSeconds`. A pose detector drops a joint for a frame
///   every now and then (the far ankle hides behind the near one); without the grace every such blip would send
///   the runner back to the start of the checks.
///
/// `CaptureReadiness.isPassingNow` and `blockingCheckIDs` always report the latest evaluation as it is;
/// `isReady` and `isDeviceReady` are the steadied verdicts.
public struct ReadinessDebouncer: Sendable, Equatable {
    /// How long the checks must pass before the capture is ready, seconds.
    public static let defaultHoldSeconds = 0.75
    /// How long a failure must last before readiness is lost, seconds (three looks at 15 per second are forgiven).
    public static let defaultGraceSeconds = 0.25

    public let holdSeconds: TimeInterval
    public let graceSeconds: TimeInterval
    private var passingSince: TimeInterval?
    private var lastPassing: TimeInterval?
    private var lastDevicePassing: TimeInterval?

    public init(holdSeconds: TimeInterval = ReadinessDebouncer.defaultHoldSeconds,
                graceSeconds: TimeInterval = ReadinessDebouncer.defaultGraceSeconds) {
        self.holdSeconds = holdSeconds.isFinite ? max(0, holdSeconds) : Self.defaultHoldSeconds
        self.graceSeconds = graceSeconds.isFinite ? max(0, graceSeconds) : Self.defaultGraceSeconds
    }

    /// Feeds one evaluation.
    /// - Parameters:
    ///   - results: the evaluator's output. An empty list is never ready.
    ///   - time: seconds on the capture clock (frame timestamps). Time running backwards starts afresh.
    public mutating func update(results: [LiveCheckResult], at time: TimeInterval) -> CaptureReadiness {
        var readiness = CaptureReadiness(results: results)
        guard time.isFinite else {
            reset()
            readiness.isReady = false
            return readiness
        }
        if let latest = [passingSince, lastPassing, lastDevicePassing].compactMap({ $0 }).max(), time < latest { reset() }

        if readiness.isDeviceReady {
            lastDevicePassing = time
        } else if let lastDevicePassing, time - lastDevicePassing < graceSeconds {
            readiness.isDeviceReady = true
        }

        var isPassing = readiness.isPassingNow
        if isPassing {
            lastPassing = time
        } else if let lastPassing, time - lastPassing < graceSeconds {
            isPassing = true        // a blip: forgiven
        }
        guard isPassing else {
            passingSince = nil
            readiness.isReady = false
            return readiness
        }
        let since = passingSince ?? time
        passingSince = since
        readiness.heldSeconds = time - since
        readiness.isReady = readiness.heldSeconds >= holdSeconds
        return readiness
    }

    /// Forgets everything.
    public mutating func reset() {
        passingSince = nil
        lastPassing = nil
        lastDevicePassing = nil
    }
}
