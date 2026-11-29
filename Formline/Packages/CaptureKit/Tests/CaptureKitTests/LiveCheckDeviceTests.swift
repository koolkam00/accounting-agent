import Core
import XCTest
@testable import CaptureKit

/// Every device and setup check at its thresholds.
final class LiveCheckDeviceTests: XCTestCase {
    private let evaluator = LiveCheckEvaluator()

    private func input(_ change: (inout LiveCheckInput) -> Void) -> LiveCheckInput {
        var input = LiveCheckInput.ideal()
        change(&input)
        return input
    }

    // MARK: Named constants

    func testDefaultThresholdsAreTheDocumentedNumbers() {
        let t = LiveCheckThresholds()
        XCTAssertEqual(t.levelPassRollDegrees, 3)
        XCTAssertEqual(t.levelFailRollDegrees, 8)
        XCTAssertEqual(t.levelPassTiltDegrees, 5)
        XCTAssertEqual(t.levelFailTiltDegrees, 10)
        XCTAssertEqual(t.steadyPassScore, 0.9)
        XCTAssertEqual(t.steadyFailScore, 0.7)
        XCTAssertEqual(t.frameRatePassTier, .fps120)
        XCTAssertEqual(t.frameRateWarnTier, .fps60)
        XCTAssertEqual(t.shutterPassSeconds, 1.0 / 500)
        XCTAssertEqual(t.shutterFailSeconds, 1.0 / 120)
        XCTAssertEqual(t.isoWarnLevel, 1600)
        XCTAssertEqual(t.minimumJointConfidence, 0.3)
        XCTAssertEqual(t.minimumVisibleJoints, 8)
        XCTAssertEqual(t.frameMarginShare, 0.03)
        XCTAssertEqual(t.treadmillSizePass, 0.45...0.80)
        XCTAssertEqual(t.treadmillSizeUsable, 0.33...0.88)
        XCTAssertEqual(t.outdoorSizePass, 0.28...0.60)
        XCTAssertEqual(t.outdoorSizeUsable, 0.20...0.75)
        XCTAssertEqual(t.anglePassDegrees, 8)
        XCTAssertEqual(t.angleFailDegrees, 20)
        XCTAssertEqual(t.lensHeightPassShare, 0.12)
        XCTAssertEqual(t.lensHeightFailShare, 0.30)
        XCTAssertEqual(t.lensHeightMaxUncorrectedTiltDegrees, 1)
        XCTAssertEqual(t.plausibleHeightCm, 100...230)
        XCTAssertEqual(t.plausibleTreadmillSpeed, 0.5...10)
        XCTAssertEqual(t.storageFailBytes, 500_000_000)
        XCTAssertEqual(t.storageWarnBytes, 2_000_000_000)
    }

    func testEveryCheckPassesForAnIdealSetup() {
        for environment in CaptureEnvironment.allCases {
            let results = evaluator.evaluate(.ideal(environment: environment))
            XCTAssertEqual(results.map(\.id), LiveCheckEvaluator.applicableChecks(for: environment))
            for result in results {
                XCTAssertEqual(result.state, .pass, "\(result.id) in \(environment): \(result.message)")
                XCTAssertNil(result.hint, "\(result.id): a passing check has nothing to fix")
            }
        }
    }

    // MARK: Phone level

    /// Roll: pass up to 3°, warn up to 8°, fail beyond, either way round.
    func testPhoneLevelRollThresholds() {
        for sign in [1.0, -1.0] {
            XCTAssertEqual(evaluator.state(.phoneLevel, input { $0.motion = .held(rollDegrees: sign * 3) }), .pass)
            XCTAssertEqual(evaluator.state(.phoneLevel, input { $0.motion = .held(rollDegrees: sign * 3.01) }), .warn)
            XCTAssertEqual(evaluator.state(.phoneLevel, input { $0.motion = .held(rollDegrees: sign * 8) }), .warn)
            XCTAssertEqual(evaluator.state(.phoneLevel, input { $0.motion = .held(rollDegrees: sign * 8.01) }), .fail)
        }
    }

    /// Tilt: pass up to 5°, warn up to 10°, fail beyond; the words say which way to tip the phone.
    func testPhoneLevelTiltThresholdsAndDirections() {
        for sign in [1.0, -1.0] {
            XCTAssertEqual(evaluator.state(.phoneLevel, input { $0.motion = .held(rollDegrees: 0, tiltDegrees: sign * 5) }), .pass)
            XCTAssertEqual(evaluator.state(.phoneLevel, input { $0.motion = .held(rollDegrees: 0, tiltDegrees: sign * 5.01) }), .warn)
            XCTAssertEqual(evaluator.state(.phoneLevel, input { $0.motion = .held(rollDegrees: 0, tiltDegrees: sign * 10) }), .warn)
            XCTAssertEqual(evaluator.state(.phoneLevel, input { $0.motion = .held(rollDegrees: 0, tiltDegrees: sign * 10.01) }), .fail)
        }
        let up = evaluator.evaluate(input { $0.motion = .held(rollDegrees: 0, tiltDegrees: 15) })[.phoneLevel]
        XCTAssertEqual(up?.message, "The lens is pointing up.")
        XCTAssertEqual(up?.hint, "Tip the phone forward until the lens looks straight ahead.")
        let down = evaluator.evaluate(input { $0.motion = .held(rollDegrees: 0, tiltDegrees: -15) })[.phoneLevel]
        XCTAssertEqual(down?.message, "The lens is pointing down.")
        XCTAssertEqual(down?.hint, "Tip the phone back until the lens looks straight ahead.")
    }

    func testPhoneLevelTakesTheWorseOfRollAndTilt() {
        XCTAssertEqual(evaluator.state(.phoneLevel, input { $0.motion = .held(rollDegrees: 2, tiltDegrees: 7) }), .warn)
        XCTAssertEqual(evaluator.state(.phoneLevel, input { $0.motion = .held(rollDegrees: 9, tiltDegrees: 7) }), .fail)
        let rolled = evaluator.evaluate(input { $0.motion = .held(rollDegrees: 9, tiltDegrees: 7) })[.phoneLevel]
        XCTAssertEqual(rolled?.message, "The phone is leaning to one side.")
        // Both failing: tilt is named, because gravity cannot correct it afterwards.
        let both = evaluator.evaluate(input { $0.motion = .held(rollDegrees: 9, tiltDegrees: 12) })[.phoneLevel]
        XCTAssertEqual(both?.message, "The lens is pointing up.")
    }

    func testPhoneLevelWithoutAReadingIsUnknownAndLyingFlatFails() {
        XCTAssertEqual(evaluator.state(.phoneLevel, input { $0.motion = nil }), .unknown)
        let flat = MotionSample(timestamp: 0, gravityDown: nil, rollDegrees: nil, tiltDegrees: -85, steadiness: 1)
        let result = evaluator.evaluate(input { $0.motion = flat })[.phoneLevel]
        XCTAssertEqual(result?.state, .fail)
        XCTAssertEqual(result?.hint, "Stand the phone upright.")
    }

    // MARK: Phone steady

    /// Steadiness: pass from 0.9, warn from 0.7, fail below.
    func testPhoneSteadyThresholds() {
        XCTAssertEqual(evaluator.state(.phoneSteady, input { $0.motion = .level(steadiness: 0.9) }), .pass)
        XCTAssertEqual(evaluator.state(.phoneSteady, input { $0.motion = .level(steadiness: 0.899) }), .warn)
        XCTAssertEqual(evaluator.state(.phoneSteady, input { $0.motion = .level(steadiness: 0.7) }), .warn)
        XCTAssertEqual(evaluator.state(.phoneSteady, input { $0.motion = .level(steadiness: 0.699) }), .fail)
        XCTAssertEqual(evaluator.state(.phoneSteady, input { $0.motion = nil }), .unknown)
    }

    // MARK: Frame rate

    /// Task rule: "frame rate (≥ 120 pass, 60 warn, lower fail)".
    func testFrameRateAtLeast120PassesSixtyWarnsLowerFails() {
        for fps in [240.0, 239.76, 120, 119.88] {
            XCTAssertEqual(evaluator.state(.frameRate, input { $0.selectedFrameRate = fps }), .pass, "\(fps)")
        }
        for fps in [60.0, 59.94, 100] {
            XCTAssertEqual(evaluator.state(.frameRate, input { $0.selectedFrameRate = fps }), .warn, "\(fps)")
        }
        for fps in [50.0, 30, 24] {
            XCTAssertEqual(evaluator.state(.frameRate, input { $0.selectedFrameRate = fps }), .fail, "\(fps)")
        }
        XCTAssertEqual(evaluator.state(.frameRate, input { $0.selectedFrameRate = nil }), .unknown)
        XCTAssertEqual(evaluator.state(.frameRate, input { $0.selectedFrameRate = 0 }), .unknown)
        let sixty = evaluator.evaluate(input { $0.selectedFrameRate = 60 })[.frameRate]
        XCTAssertEqual(sixty?.message, "60 frames per second. Ground contact time will be an estimate.")
        XCTAssertEqual(sixty?.blocksCapture, false, "the spec analyses 60 fps clips, so 60 fps must not stop the capture")
    }

    // MARK: Shutter and light

    /// Exposure: pass up to 1/500 s, warn up to 1/120 s, fail slower. A very high ISO turns a pass into a warning.
    func testShutterThresholds() {
        XCTAssertEqual(evaluator.state(.shutterSpeed, input { $0.exposureDurationSeconds = 1.0 / 500 }), .pass)
        XCTAssertEqual(evaluator.state(.shutterSpeed, input { $0.exposureDurationSeconds = 1.0 / 499 }), .warn)
        XCTAssertEqual(evaluator.state(.shutterSpeed, input { $0.exposureDurationSeconds = 1.0 / 240 }), .warn)
        XCTAssertEqual(evaluator.state(.shutterSpeed, input { $0.exposureDurationSeconds = 1.0 / 120 }), .warn)
        XCTAssertEqual(evaluator.state(.shutterSpeed, input { $0.exposureDurationSeconds = 1.0 / 119 }), .fail)
        XCTAssertEqual(evaluator.state(.shutterSpeed, input { $0.exposureDurationSeconds = nil }), .unknown)
        XCTAssertEqual(evaluator.state(.shutterSpeed, input { $0.iso = 1600 }), .pass)
        XCTAssertEqual(evaluator.state(.shutterSpeed, input { $0.iso = 1601 }), .warn)
        XCTAssertEqual(evaluator.state(.shutterSpeed, input { $0.iso = nil }), .pass)
    }

    func testShutterIsAdvisorySoItNeverStopsTheCapture() {
        let result = evaluator.evaluate(input { $0.exposureDurationSeconds = 1.0 / 30 })[.shutterSpeed]
        XCTAssertEqual(result?.state, .fail)
        XCTAssertEqual(result?.severity, .advisory)
        XCTAssertEqual(result?.blocksCapture, false)
        XCTAssertEqual(result?.hint, "Move to brighter light.")
    }

    // MARK: Storage and temperature

    /// Free space: fail under 500 MB, warn under 2 GB.
    func testStorageThresholds() {
        XCTAssertEqual(evaluator.state(.storage, input { $0.freeDiskBytes = 499_999_999 }), .fail)
        XCTAssertEqual(evaluator.state(.storage, input { $0.freeDiskBytes = 500_000_000 }), .warn)
        XCTAssertEqual(evaluator.state(.storage, input { $0.freeDiskBytes = 1_999_999_999 }), .warn)
        XCTAssertEqual(evaluator.state(.storage, input { $0.freeDiskBytes = 2_000_000_000 }), .pass)
        XCTAssertEqual(evaluator.state(.storage, input { $0.freeDiskBytes = nil }), .unknown)
    }

    func testThermalStates() {
        XCTAssertEqual(evaluator.state(.thermalState, input { $0.thermalState = .nominal }), .pass)
        XCTAssertEqual(evaluator.state(.thermalState, input { $0.thermalState = .fair }), .pass)
        XCTAssertEqual(evaluator.state(.thermalState, input { $0.thermalState = .serious }), .warn)
        XCTAssertEqual(evaluator.state(.thermalState, input { $0.thermalState = .critical }), .fail)
        XCTAssertEqual(evaluator.state(.thermalState, input { $0.thermalState = nil }), .unknown)
        XCTAssertEqual(CaptureThermalState.allCases.sorted(), [.nominal, .fair, .serious, .critical])
    }

    // MARK: What the runner types in

    func testHeightMustBeEnteredAndPlausible() {
        XCTAssertEqual(evaluator.state(.heightEntered, input { $0.runnerHeightCm = nil }), .fail)
        XCTAssertEqual(evaluator.state(.heightEntered, input { $0.runnerHeightCm = 0 }), .fail)
        XCTAssertEqual(evaluator.state(.heightEntered, input { $0.runnerHeightCm = 99.9 }), .fail)
        XCTAssertEqual(evaluator.state(.heightEntered, input { $0.runnerHeightCm = 100 }), .pass)
        XCTAssertEqual(evaluator.state(.heightEntered, input { $0.runnerHeightCm = 230 }), .pass)
        XCTAssertEqual(evaluator.state(.heightEntered, input { $0.runnerHeightCm = 230.1 }), .fail)
        XCTAssertEqual(evaluator.state(.heightEntered, input { $0.runnerHeightCm = .nan }), .fail)
        XCTAssertEqual(evaluator.evaluate(input { $0.runnerHeightCm = nil })[.heightEntered]?.hint, "Enter your height on the phone.")
    }

    /// Task rule: "treadmill speed entered (treadmill only)".
    func testTreadmillSpeedIsRequiredOnATreadmillOnly() {
        XCTAssertEqual(evaluator.state(.treadmillSpeedEntered, input { $0.treadmillSpeedMetersPerSecond = nil }), .fail)
        XCTAssertEqual(evaluator.state(.treadmillSpeedEntered, input { $0.treadmillSpeedMetersPerSecond = 0.49 }), .fail)
        XCTAssertEqual(evaluator.state(.treadmillSpeedEntered, input { $0.treadmillSpeedMetersPerSecond = 0.5 }), .pass)
        XCTAssertEqual(evaluator.state(.treadmillSpeedEntered, input { $0.treadmillSpeedMetersPerSecond = 10 }), .pass)
        XCTAssertEqual(evaluator.state(.treadmillSpeedEntered, input { $0.treadmillSpeedMetersPerSecond = 10.1 }), .fail)

        var outdoor = LiveCheckInput.ideal(environment: .outdoor)
        outdoor.treadmillSpeedMetersPerSecond = nil
        let results = evaluator.evaluate(outdoor)
        XCTAssertNil(results[.treadmillSpeedEntered], "not a check outdoors")
        XCTAssertEqual(results.count, LiveCheckID.allCases.count - 1)
        XCTAssertFalse(LiveCheckEvaluator.applicableChecks(for: .outdoor).contains(.treadmillSpeedEntered))
        XCTAssertEqual(LiveCheckEvaluator.applicableChecks(for: .treadmill), LiveCheckID.allCases)
    }

    // MARK: Severity

    func testDefaultSeveritiesAndOverrides() {
        let advisory: Set<LiveCheckID> = [.singlePerson, .lensHeight, .shutterSpeed]
        for id in LiveCheckID.allCases {
            XCTAssertEqual(id.defaultSeverity, advisory.contains(id) ? .advisory : .blocking, "\(id)")
        }
        let relaxed = LiveCheckEvaluator(severityOverrides: [.phoneLevel: .advisory, .singlePerson: .blocking])
        let results = relaxed.evaluate(input { $0.motion = nil })
        XCTAssertEqual(results[.phoneLevel]?.severity, .advisory)
        XCTAssertEqual(results[.phoneLevel]?.blocksCapture, false)
        XCTAssertEqual(results[.singlePerson]?.severity, .blocking)
    }

    func testEveryCheckHasATitleASymbolAndACategory() {
        XCTAssertEqual(LiveCheckID.allCases.count, 14)
        XCTAssertEqual(Set(LiveCheckID.allCases.map(\.title)).count, 14)
        for id in LiveCheckID.allCases {
            XCTAssertFalse(id.symbolName.isEmpty)
        }
        XCTAssertEqual(LiveCheckID.allCases.filter { $0.category == .setup }, [.heightEntered, .treadmillSpeedEntered])
        XCTAssertEqual(LiveCheckID.allCases.filter { $0.category == .device },
                       [.storage, .thermalState, .frameRate, .phoneSteady, .phoneLevel, .shutterSpeed])
        // Status is never colour alone: every state has a text label and a symbol.
        XCTAssertEqual(Set(LiveCheckState.allCases.map(\.label)).count, 4)
        XCTAssertEqual(Set(LiveCheckState.allCases.map(\.symbolName)).count, 4)
    }

    /// The raw values travel to the Watch as tokens; renaming one would break the wire format.
    func testRawValuesAreStable() {
        XCTAssertEqual(LiveCheckID.allCases.map(\.rawValue), [
            "heightEntered", "treadmillSpeedEntered", "storage", "thermalState", "frameRate", "phoneSteady", "phoneLevel",
            "runnerVisible", "singlePerson", "runnerInFrame", "runnerSize", "cameraAngle", "lensHeight", "shutterSpeed",
        ])
    }
}
