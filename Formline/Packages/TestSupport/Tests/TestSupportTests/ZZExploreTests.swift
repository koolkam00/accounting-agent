import Core
import XCTest
import TestSupport

final class ZZExploreTests: XCTestCase {
    func testSpeedRange() throws {
        var line = ""
        var last = ""
        for tenth in stride(from: 5, through: 125, by: 1) {
            let speed = Double(tenth) / 10
            var config = SyntheticRunnerConfig.typical(speed: speed)
            config.durationSeconds = 1
            var state = "ok"
            do { _ = try SyntheticRunner(config: config).generate() } catch SyntheticRunnerError.infeasibleKinematics { state = "INFEASIBLE" } catch SyntheticRunnerError.invalidConfiguration(let r) { state = "INVALID(\(r))" } catch { state = "OTHER" }
            if state != last { line += "\(speed): \(state) | "; last = state }
        }
        print("RANGE " + line)
    }
}
