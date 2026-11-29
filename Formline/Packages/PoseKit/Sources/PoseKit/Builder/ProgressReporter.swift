import Core
import Foundation

/// Turns "frames read" into a progress value in 0…1 that never goes backwards and is not reported more often
/// than it is worth.
struct ProgressReporter {
    /// Progress is held here until the clip has really ended, however many frames arrive.
    static let ceilingBeforeFinish = 0.99

    private let expectedFrames: Double?
    private let step: Double
    private let report: (@Sendable (Double) -> Void)?
    private var framesDone = 0.0
    private var lastReported: Double?

    init(description: FrameSourceDescription, step: Double, report: (@Sendable (Double) -> Void)?) {
        self.report = report
        self.step = step.isFinite ? min(1, max(0, step)) : 0
        if let duration = description.durationSeconds, duration.isFinite, description.nominalFPS.isFinite {
            let frames = (duration * description.nominalFPS).rounded()
            expectedFrames = frames >= 1 ? frames : nil
        } else {
            expectedFrames = nil
        }
    }

    mutating func start() {
        emit(0)
    }

    mutating func frameDone() {
        framesDone += 1
        guard let expectedFrames else { return }
        let fraction = min(Self.ceilingBeforeFinish, framesDone / expectedFrames)
        if let last = lastReported, fraction < last + step { return }
        emit(fraction)
    }

    mutating func finish() {
        emit(1)
    }

    private mutating func emit(_ value: Double) {
        if let last = lastReported, value <= last { return }
        lastReported = value
        report?(value)
    }
}
