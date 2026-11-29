#if canImport(SwiftUI)
import Core
import SwiftUI

/// Progress through the analysis stages: an overall bar and the list of stages, each marked done,
/// in progress or not started by a different symbol (and by weight for the current one).
///
/// VoiceOver reads one element that updates as the analysis moves on:
/// "Analysis progress, Step 4 of 7, Finding your steps, 55 percent".
public struct StageProgressView: View {
    private let model: StageProgressModel

    @ScaledMetric(relativeTo: .body) private var barHeight: CGFloat = Sizing.progressBarHeight

    /// Straight from the pipeline's progress callback.
    public init(_ progress: AnalysisProgress) {
        model = StageProgressModel(progress)
    }

    /// From a prepared model.
    public init(model: StageProgressModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                bar
                Text(model.percentText)
                    .font(.formline(.caption))
                    .foregroundStyle(ColorToken.textSecondary)
            }
            VStack(alignment: .leading, spacing: Spacing.sm) {
                ForEach(model.steps) { step in
                    row(for: step)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.accessibilityLabel)
        .accessibilityValue(model.accessibilityValue)
        .accessibilityAddTraits(.updatesFrequently)
    }

    private var bar: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let filled: CGFloat = model.fraction > 0 ? max(barHeight, CGFloat(model.fraction) * width) : 0
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(ColorToken.surfaceRaised)
                Capsule()
                    .fill(ColorToken.accent)
                    .frame(width: min(width, filled))
                    .motionSafeAnimation(value: model.fraction)
                Capsule()
                    .strokeBorder(ColorToken.border, lineWidth: Sizing.outlineWidth)
            }
        }
        .frame(height: barHeight)
        .environment(\.layoutDirection, .leftToRight)
    }

    private func row(for step: StageProgressModel.Step) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
            Image(systemName: step.state.symbol)
                .foregroundStyle(step.state == .upcoming ? ColorToken.border : ColorToken.accent)
            Text(step.title)
                .foregroundStyle(step.state == .upcoming ? ColorToken.textSecondary : ColorToken.textPrimary)
        }
        .font(.formline(step.state == .current ? .bodyEmphasis : .body))
    }
}

// Previews need Xcode's macro plugin. Builds without it can pass -DFORMLINE_NO_PREVIEWS.
#if DEBUG && !FORMLINE_NO_PREVIEWS
#Preview("StageProgressView") {
    Card {
        StageProgressView(AnalysisProgress(stage: .detectingSteps, fraction: 0.55))
    }
    .padding(Spacing.lg)
    .background(ColorToken.surface)
}

#Preview("StageProgressView, dark at AX5") {
    Card {
        StageProgressView(AnalysisProgress(stage: .choosingFocus, fraction: 0.9))
    }
    .padding(Spacing.lg)
    .background(ColorToken.surface)
    .dynamicTypeSize(.accessibility5)
    .preferredColorScheme(.dark)
}
#endif
#endif
