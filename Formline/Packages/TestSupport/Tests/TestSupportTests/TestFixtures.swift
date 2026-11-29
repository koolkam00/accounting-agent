import Core
import XCTest
@testable import TestSupport

/// Shared helpers for the TestSupport suites.
enum Runs {
    /// Every named preset, with a label for failure messages.
    static let presets: [(name: String, config: SyntheticRunnerConfig)] = [
        ("typical", .typical), ("overstrider", .overstrider), ("bouncy", .bouncy), ("stiffLanding", .stiffLanding),
        ("forefoot", .forefoot), ("backwardLean", .backwardLean), ("treadmill4.0", .treadmill(beltSpeed: 4.0)),
        ("outdoorOutAndBack", .outdoorOutAndBack), ("slow", .slow), ("fast", .fast), ("noisy", .noisy), ("yawed12", .yawed(degrees: 12)),
    ]

    /// A shorter clip of a preset, to keep the suites quick (the gait is periodic, so 4 s shows everything).
    static func short(_ config: SyntheticRunnerConfig, seconds: Double = 4, fps: Double = 240) -> SyntheticRunnerConfig {
        var copy = config
        copy.durationSeconds = seconds
        copy.fps = fps
        return copy
    }

    static func generate(_ config: SyntheticRunnerConfig, file: StaticString = #filePath, line: UInt = #line) throws -> SyntheticRun {
        try SyntheticRunner(config: config).generate()
    }

    static func model(_ config: SyntheticRunnerConfig) throws -> SagittalRunnerModel {
        try SagittalRunnerModel(parameters: config.modelParameters)
    }
}

extension PoseFrame {
    /// Distance between two joints in pixels, when both are present.
    func length(_ a: JointName, _ b: JointName) -> Double? {
        guard let pa = position(a), let pb = position(b) else { return nil }
        return pa.distance(to: pb)
    }
}

extension SyntheticGroundTruth {
    func events(_ kind: GaitEventKind, side: BodySide? = nil) -> [GaitEvent] {
        events.filter { $0.kind == kind && (side == nil || $0.side == side) }
    }

    /// Initial contacts paired with the same foot's toe-off, when that toe-off is in view in the same pass.
    func stances() -> [(contact: GaitEvent, toeOff: GaitEvent)] {
        var result: [(GaitEvent, GaitEvent)] = []
        for contact in events(.initialContact) {
            guard let pass = passes.first(where: { $0.contains(frameIndex: contact.frameIndex) }) else { continue }
            let candidates = events(.toeOff, side: contact.side).filter { $0.time > contact.time && pass.contains(frameIndex: $0.frameIndex) }
            if let toeOff = candidates.min(by: { $0.time < $1.time }) { result.append((contact, toeOff)) }
        }
        return result
    }
}

func XCTAssertInBand(_ value: Double?, _ band: ClosedRange<Double>, _ message: String, file: StaticString = #filePath, line: UInt = #line) {
    guard let value else {
        XCTFail("\(message): no value", file: file, line: line)
        return
    }
    XCTAssertTrue(band.contains(value), "\(message): \(value) is outside \(band)", file: file, line: line)
}
