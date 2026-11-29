import Core
import Foundation
import TestSupport
@testable import GaitKit

/// Runs the detector over the prescribed grid and gathers event errors per cell.
enum AccuracyGrid {
    struct Cell {
        var footKeypoints: Bool
        var environment: CaptureEnvironment
        var fps: Double
        var preset: String
        var isNoisy: Bool
        var contact: EventComparison
        var toeOff: EventComparison
        var stepCount: Int
        var validStepCount: Int
        var truthContactCount: Int
    }

    /// Extra seeds for the noisy preset, so its bounds do not hang on one draw.
    static let noisySeeds: [UInt64] = [20_240_601, 7, 1_234_567]

    static func cells(footKeypoints: Bool, configuration: GaitConfiguration = GaitConfiguration()) throws -> [Cell] {
        var cells: [Cell] = []
        for environment in SyntheticClips.environments {
            for fps in SyntheticClips.frameRates {
                for preset in SyntheticClips.presets {
                    let seeds: [UInt64?] = preset.isNoisy ? noisySeeds.map { Optional($0) } : [nil]
                    var cell = Cell(footKeypoints: footKeypoints, environment: environment, fps: fps, preset: preset.name, isNoisy: preset.isNoisy,
                                    contact: EventComparison(), toeOff: EventComparison(), stepCount: 0, validStepCount: 0, truthContactCount: 0)
                    for seed in seeds {
                        let run = try SyntheticClips.run(SyntheticClips.config(preset.config, fps: fps, environment: environment,
                                                                               footKeypoints: footKeypoints, seed: seed))
                        let analysis = SyntheticClips.analyze(run, configuration: configuration)
                        cell.contact.merge(EventComparison.compare(.initialContact, analysis: analysis, run: run))
                        cell.toeOff.merge(EventComparison.compare(.toeOff, analysis: analysis, run: run))
                        cell.stepCount += analysis.steps.count
                        cell.validStepCount += analysis.validSteps.count
                        cell.truthContactCount += run.truth.initialContacts.count
                    }
                    cells.append(cell)
                }
            }
        }
        return cells
    }

    static func pooled(_ cells: [Cell], _ kind: GaitEventKind) -> EventComparison {
        var total = EventComparison()
        for cell in cells { total.merge(kind == .initialContact ? cell.contact : cell.toeOff) }
        return total
    }

    static func describe(_ comparison: EventComparison, fps: Double) -> String {
        let framesPerMs = fps / 1000
        return String(format: "n=%3d bias %+6.1f ms | MAE %5.1f ms (%.2f fr) | worst %5.1f ms (%.2f fr) | missed %d/%d extra %d",
                      comparison.count, comparison.meanMs, comparison.meanAbsoluteMs, comparison.meanAbsoluteMs * framesPerMs,
                      comparison.worstMs, comparison.worstMs * framesPerMs, comparison.missedExpected, comparison.expected,
                      comparison.unmatchedDetections)
    }

    /// The table quoted in the GaitKit report.
    static func table(_ cells: [Cell], title: String) -> String {
        var lines: [String] = ["", "=== \(title) ==="]
        for footKeypoints in [true, false] where cells.contains(where: { $0.footKeypoints == footKeypoints }) {
            for environment in SyntheticClips.environments {
                for fps in SyntheticClips.frameRates {
                    let group = cells.filter { $0.footKeypoints == footKeypoints && $0.environment == environment && $0.fps == fps }
                    let label = "\(footKeypoints ? "FootPose" : "ankle") \(environment.rawValue) \(Int(fps)) fps"
                    for (name, subset) in [("clean", group.filter { !$0.isNoisy }), ("noisy", group.filter(\.isNoisy))] {
                        lines.append("\(label) \(name) IC: \(describe(pooled(subset, .initialContact), fps: fps))")
                        lines.append("\(label) \(name) TO: \(describe(pooled(subset, .toeOff), fps: fps))")
                    }
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    static func perPresetTable(_ cells: [Cell], title: String) -> String {
        var lines: [String] = ["", "=== \(title) (bias ms: IC / TO) ==="]
        for cell in cells {
            lines.append(String(format: "%@ %@ %3.0f fps %@: IC %+6.1f (worst %5.1f)  TO %+6.1f (worst %5.1f)  steps %d valid %d truth contacts %d",
                                cell.footKeypoints ? "FootPose" : "ankle", cell.environment.rawValue, cell.fps,
                                cell.preset.padding(toLength: 11, withPad: " ", startingAt: 0),
                                cell.contact.meanMs, cell.contact.worstMs, cell.toeOff.meanMs, cell.toeOff.worstMs,
                                cell.stepCount, cell.validStepCount, cell.truthContactCount))
        }
        return lines.joined(separator: "\n")
    }
}
