import Core
import Foundation
import TestSupport
import XCTest
@testable import MetricsKit

/// Scratch.
final class ZZExploreTests: XCTestCase {
    static func table(_ configs: [(String, SyntheticRunnerConfig)], catalog: BandsCatalog, settings: MetricsEngine.Settings = .init(), smooths: Bool = true) throws {
        let metrics: [MetricID] = MetricID.mvpSideMetrics
        print("scenario".padding(toLength: 22, withPad: " ", startingAt: 0), metrics.map { $0.rawValue.padding(toLength: 9, withPad: " ", startingAt: 0) }.joined())
        for (name, config) in configs {
            let scenario = try Scenario(config, catalog: catalog, settings: settings, smooths: smooths)
            let cells = metrics.map { metric -> String in
                var text = "n/t"
                if let measured = scenario.number(metric), let truth = scenario.truth(metric) {
                    let error = measured - truth
                    text = (error >= 0 ? "+" : "-") + String(Int((abs(error) * 100).rounded())).leftPad(3)
                    text = text.prefix(text.count - 2) + "." + text.suffix(2)
                } else if scenario.number(metric) == nil { text = "nr" }
                let tier = scenario.tier(metric).map { String($0.rawValue.prefix(1)) } ?? "?"
                return (text + tier).padding(toLength: 9, withPad: " ", startingAt: 0)
            }
            print(name.padding(toLength: 22, withPad: " ", startingAt: 0), cells.joined())
        }
    }

    func testPrintErrors() throws {
        let catalog = try Fixtures.catalog()
        var configs: [(String, SyntheticRunnerConfig)] = []
        let presets: [(String, SyntheticRunnerConfig)] = [("typical", .typical), ("overstrider", .overstrider), ("bouncy", .bouncy),
            ("stiff", .stiffLanding), ("forefoot", .forefoot), ("backLean", .backwardLean), ("slow", .slow), ("fast", .fast)]
        for (name, preset) in presets {
            configs.append(("\(name) tm 240", preset.clip(fps: 240)))
        }
        print("--- presets, foot low-pass on")
        try Self.table(configs, catalog: catalog, settings: .init(lowPassesFootAngle: true))
        print("--- presets, foot low-pass off")
        try Self.table(configs, catalog: catalog, settings: .init(lowPassesFootAngle: false))
        print("--- presets, no 1-euro")
        try Self.table(configs, catalog: catalog, settings: .init(lowPassesFootAngle: true), smooths: false)
        var more: [(String, SyntheticRunnerConfig)] = []
        var left = SyntheticRunnerConfig.typical.clip(fps: 240); left.treadmillNearSide = .left
        more.append(("typical tm left", left))
        var roll = SyntheticRunnerConfig.typical.clip(fps: 240); roll.cameraRollDegrees = 5
        more.append(("typical tm roll5", roll))
        var rollOut = SyntheticRunnerConfig.typical.outdoors.clip(fps: 240, seconds: 9); rollOut.cameraRollDegrees = -4
        more.append(("typical out roll-4", rollOut))
        var rtl = SyntheticRunnerConfig.typical.outdoors.clip(fps: 240, seconds: 9); rtl.firstPassDirection = .rightToLeft
        more.append(("typical out rtl", rtl))
        var yaw = SyntheticRunnerConfig.yawed(degrees: 12).clip(fps: 240)
        more.append(("yaw12 tm", yaw))
        yaw.includeFootKeypoints = false
        var nofoot = SyntheticRunnerConfig.typical.clip(fps: 240); nofoot.includeFootKeypoints = false
        more.append(("typical nofoot", nofoot))
        var nofootOver = SyntheticRunnerConfig.overstrider.clip(fps: 240); nofootOver.includeFootKeypoints = false
        more.append(("overstr nofoot", nofootOver))
        var lift = SyntheticRunnerConfig.typical.clip(fps: 240); lift.heelKeypointLiftMeters = 0.02
        more.append(("heel lift", lift))
        print("--- more")
        try Self.table(more, catalog: catalog, settings: .init(lowPassesFootAngle: true))
    }
}

extension String {
    func leftPad(_ length: Int) -> String { count >= length ? self : String(repeating: "0", count: length - count) + self }
}
