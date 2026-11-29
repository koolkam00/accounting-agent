import Foundation

/// Whether recording may start: every blocking check is `.pass` or `.warn`, and has been for a moment.
///
/// Made by `ReadinessDebouncer`, which steadies `isReady` and `isDeviceReady`: readiness is reached only after
/// the checks have held for the debounce period, and is not lost to a one-frame blip. So for a moment `isReady`
/// can still be true while `blockingCheckIDs` lists a check; `isPassingNow` is the unsteadied truth.
public struct CaptureReadiness: Sendable, Equatable {
    /// True once no blocking check has been failing or unknown for the whole debounce period.
    public var isReady: Bool
    /// True when no blocking check is failing or unknown in the latest evaluation (no debounce).
    public var isPassingNow: Bool
    /// How long the checks have been passing without a break, seconds.
    public var heldSeconds: TimeInterval
    /// The blocking checks that stop the capture right now, in `LiveCheckID.allCases` order.
    public var blockingCheckIDs: [LiveCheckID]
    /// True when no `.setup` or `.device` check is blocking, whatever the runner is doing. This is what must stay
    /// true while armed: outdoors the runner is meant to walk out of the picture then.
    public var isDeviceReady: Bool
    /// Number of checks evaluated and how many of them are `.pass`.
    public var totalCheckCount: Int
    public var passedCheckCount: Int

    public init(isReady: Bool, isPassingNow: Bool, heldSeconds: TimeInterval, blockingCheckIDs: [LiveCheckID],
                isDeviceReady: Bool, totalCheckCount: Int, passedCheckCount: Int) {
        self.isReady = isReady
        self.isPassingNow = isPassingNow
        self.heldSeconds = heldSeconds
        self.blockingCheckIDs = blockingCheckIDs
        self.isDeviceReady = isDeviceReady
        self.totalCheckCount = totalCheckCount
        self.passedCheckCount = passedCheckCount
    }

    /// Before any check has run.
    public static let notReady = CaptureReadiness(isReady: false, isPassingNow: false, heldSeconds: 0, blockingCheckIDs: [],
                                                  isDeviceReady: false, totalCheckCount: 0, passedCheckCount: 0)

    /// Readiness from one evaluation, with no memory: `isReady` equals `isPassingNow`.
    public init(results: [LiveCheckResult]) {
        let blocking = results.filter(\.blocksCapture).map(\.id)
        self.init(isReady: !results.isEmpty && blocking.isEmpty, isPassingNow: !results.isEmpty && blocking.isEmpty, heldSeconds: 0,
                  blockingCheckIDs: blocking,
                  isDeviceReady: !results.isEmpty && !blocking.contains { $0.category != .framing },
                  totalCheckCount: results.count, passedCheckCount: results.filter { $0.state == .pass }.count)
    }
}
