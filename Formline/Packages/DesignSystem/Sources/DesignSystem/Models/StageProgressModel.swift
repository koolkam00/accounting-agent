import Core
import Foundation

/// The content of a `StageProgressView`: the analysis stages in order, each done, current or upcoming.
public struct StageProgressModel: Sendable, Equatable {
    /// Where a stage is relative to the one running now.
    public enum StepState: String, Sendable, CaseIterable {
        case done
        case current
        case upcoming

        /// A different shape per state, so the list reads without colour.
        public var symbol: String {
            switch self {
            case .done: IconName.stageDone
            case .current: IconName.stageCurrent
            case .upcoming: IconName.stageUpcoming
            }
        }

        /// Spoken after the stage title, so the state does not depend on the icon.
        public var spokenLabel: String {
            switch self {
            case .done: "done"
            case .current: "in progress"
            case .upcoming: "not started"
            }
        }
    }

    /// One row of the stage list.
    public struct Step: Sendable, Equatable, Identifiable {
        public var stage: AnalysisStage
        public var title: String
        public var state: StepState

        public var id: AnalysisStage { stage }
        /// "Finding your steps, in progress".
        public var accessibilityLabel: String { "\(title), \(state.spokenLabel)" }
    }

    public var currentStage: AnalysisStage
    /// 0…1 across the whole analysis.
    public var fraction: Double

    /// - Parameter fraction: Overall progress; clamped to 0…1, and 0 if not finite.
    public init(stage: AnalysisStage, fraction: Double) {
        currentStage = stage
        self.fraction = fraction.isFinite ? min(1, max(0, fraction)) : 0
    }

    /// From the pipeline's progress callback.
    public init(_ progress: AnalysisProgress) {
        self.init(stage: progress.stage, fraction: progress.fraction)
    }

    /// Plain-language name of a stage.
    public static func title(for stage: AnalysisStage) -> String {
        switch stage {
        case .readingFrames: "Reading the video"
        case .findingRunner: "Finding you in the frame"
        case .smoothing: "Steadying the motion"
        case .detectingSteps: "Finding your steps"
        case .measuring: "Measuring your form"
        case .choosingFocus: "Choosing your Focus"
        case .saving: "Saving"
        }
    }

    /// All stages in pipeline order with their state relative to the current one.
    public var steps: [Step] {
        let stages = AnalysisStage.allCases
        let currentIndex = stages.firstIndex(of: currentStage) ?? 0
        return stages.enumerated().map { index, stage in
            let state: StepState = index < currentIndex ? .done : (index == currentIndex ? .current : .upcoming)
            return Step(stage: stage, title: Self.title(for: stage), state: state)
        }
    }

    /// Name of the stage running now.
    public var currentTitle: String { Self.title(for: currentStage) }

    /// Whole percent, 0…100.
    public var percent: Int { Int((fraction * 100).rounded()) }

    /// "55%".
    public var percentText: String { "\(percent)%" }

    /// VoiceOver label for the whole view.
    public var accessibilityLabel: String { "Analysis progress" }

    /// "Step 4 of 7, Finding your steps, 55 percent".
    public var accessibilityValue: String {
        let stages = AnalysisStage.allCases
        let position = (stages.firstIndex(of: currentStage) ?? 0) + 1
        return "Step \(position) of \(stages.count), \(currentTitle), \(percent) percent"
    }
}
