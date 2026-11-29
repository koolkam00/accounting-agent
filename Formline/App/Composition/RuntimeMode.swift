import Foundation

/// Which implementations the composition root wires up (contract B4).
///
/// Both code paths are compiled into the same binary; the choice is made once, at launch, from
/// `RuntimeMode.detect(arguments:environment:hasCamera:)`.
enum RuntimeMode: String, Sendable, CaseIterable, Equatable {
    /// Real camera, Vision pose, HealthKit.
    case device
    /// Synthetic runner, synthetic clips and fixture workouts from TestSupport. No camera, video or Watch needed.
    case simulated
}

extension RuntimeMode {
    /// Launch argument that forces simulated mode: `-FormlineSimulated YES` (what the UI tests pass).
    static let simulatedLaunchArgument = "-FormlineSimulated"

    /// Environment variable with the same effect: `FORMLINE_SIMULATED=1`.
    static let simulatedEnvironmentKey = "FORMLINE_SIMULATED"

    /// Present in the environment of every process the iOS Simulator launches.
    static let simulatorEnvironmentKey = "SIMULATOR_UDID"

    /// Chooses the mode from launch inputs. Pure: no globals, no I/O.
    ///
    /// `.simulated` when any of these holds, checked in this order:
    /// 1. launched with `-FormlineSimulated YES` (or `FORMLINE_SIMULATED=1` in the environment);
    /// 2. the process runs inside the iOS Simulator;
    /// 3. the device has no camera.
    /// Otherwise `.device`.
    ///
    /// An explicit `-FormlineSimulated NO` only declines to force simulated mode. It cannot force
    /// `.device` where there is no camera to film with.
    static func detect(arguments: [String], environment: [String: String], hasCamera: Bool) -> RuntimeMode {
        if requestsSimulation(arguments: arguments, environment: environment) { return .simulated }
        if isSimulator(environment: environment) { return .simulated }
        return hasCamera ? .device : .simulated
    }

    /// True for `-FormlineSimulated YES` (also `TRUE`, `1`, `ON`, any letter case), for the bare flag
    /// with no value, and for a truthy `FORMLINE_SIMULATED` environment value.
    static func requestsSimulation(arguments: [String], environment: [String: String]) -> Bool {
        if let index = arguments.lastIndex(of: simulatedLaunchArgument) {
            let next = arguments.index(after: index)
            // A following token that is itself a flag (or nothing at all) means the flag was passed bare.
            guard next < arguments.endIndex, !arguments[next].hasPrefix("-") else { return true }
            return isTruthy(arguments[next])
        }
        if let value = environment[simulatedEnvironmentKey] {
            return isTruthy(value)
        }
        return false
    }

    /// True when the environment belongs to a process launched by the iOS Simulator.
    static func isSimulator(environment: [String: String]) -> Bool {
        guard let udid = environment[simulatorEnvironmentKey] else { return false }
        return !udid.isEmpty
    }

    private static func isTruthy(_ value: String) -> Bool {
        switch value.trimmingCharacters(in: .whitespaces).lowercased() {
        case "yes", "true", "1", "on": true
        default: false
        }
    }
}
