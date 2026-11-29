import Core
import Foundation
import TestSupport
@testable import PoseKit

/// Counts calls from any task. The lock protects `value`.
final class CallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func increment() {
        lock.lock()
        defer { lock.unlock() }
        value += 1
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

/// Collects progress callbacks in the order they arrive. The lock protects `recorded`.
final class ProgressRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [Double] = []

    func record(_ value: Double) {
        lock.lock()
        defer { lock.unlock() }
        recorded.append(value)
    }

    var values: [Double] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }
}

struct TestFailure: Error, Equatable, Sendable {
    var label: String
}

/// A pose provider that counts its calls and can cancel the calling task, or throw, at a chosen frame.
struct ScriptedPoseProvider: PoseProvider {
    var base = SyntheticPoseProvider()
    var cancelAtFrameIndex: Int?
    var throwAtFrameIndex: Int?
    let calls = CallCounter()

    var modelIdentifier: String { base.modelIdentifier }

    func poses(in frame: VideoFrame) async throws -> [PoseFrame] {
        calls.increment()
        if frame.index == throwAtFrameIndex { throw TestFailure(label: "pose provider, frame \(frame.index)") }
        if frame.index == cancelAtFrameIndex {
            // Cancels the task that is running the builder — deterministic, no sleeping, no racing.
            withUnsafeCurrentTask { $0?.cancel() }
        }
        return try await base.poses(in: frame)
    }
}

/// A foot provider that is available and fails on a chosen frame.
struct ThrowingFootProvider: FootKeypointProvider {
    var throwAtFrameIndex: Int
    var isAvailable: Bool { true }
    var modelIdentifier: String? { "footpose-test" }

    func footKeypoints(in frame: VideoFrame, body: PoseFrame) async throws -> [JointName: Keypoint] {
        if frame.index == throwAtFrameIndex { throw TestFailure(label: "foot provider, frame \(frame.index)") }
        return [:]
    }
}

/// A foot provider that counts how often it is asked and answers with fixed joints (some of them not foot joints).
struct CountingFootProvider: FootKeypointProvider {
    var isAvailable: Bool
    var answer: [JointName: Keypoint]
    let calls = CallCounter()
    var modelIdentifier: String? { isAvailable ? "footpose-test" : nil }

    func footKeypoints(in frame: VideoFrame, body: PoseFrame) async throws -> [JointName: Keypoint] {
        calls.increment()
        return answer
    }
}

extension PoseFrame {
    /// The frame without the six FootPose joints — what a body detector reports.
    var bodyOnly: PoseFrame {
        PoseFrame(index: index, timestamp: timestamp, joints: joints.filter { !$0.key.isFootModelJoint })
    }

    var footJoints: [JointName: Keypoint] { joints.filter { $0.key.isFootModelJoint } }
}
