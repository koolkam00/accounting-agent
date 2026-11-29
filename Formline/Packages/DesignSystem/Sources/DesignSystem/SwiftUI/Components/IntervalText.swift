#if canImport(SwiftUI)
import Core
import SwiftUI

/// The "± band" beside a value: "±3 spm", or "Estimate ±17 ms" for ground contact time at 60 fps.
/// VoiceOver reads it in words ("plus or minus 3 steps per minute").
///
/// An interval with nothing honest to show (`IntervalTextModel.isDisplayable` is false, e.g. zero width)
/// draws nothing rather than "±0".
public struct IntervalText: View {
    private let model: IntervalTextModel

    /// Any interval: "±", a range, or one with a lead-in such as "Estimate".
    public init(_ model: IntervalTextModel) {
        self.model = model
    }

    /// "±" half the width of a value's 95 % interval.
    public init(interval95: ValueInterval, unit: UnitText, fractionDigits: Int = 0) {
        model = .plusMinus(interval95: interval95, unit: unit, fractionDigits: fractionDigits)
    }

    public var body: some View {
        if model.isDisplayable {
            Text(model.text)
                .font(.formline(.caption))
                .foregroundStyle(ColorToken.textSecondary)
                .accessibilityLabel(model.accessibilityLabel)
        }
    }
}

// Previews need Xcode's macro plugin. Builds without it can pass -DFORMLINE_NO_PREVIEWS.
#if DEBUG && !FORMLINE_NO_PREVIEWS
#Preview("IntervalText") {
    VStack(alignment: .leading, spacing: Spacing.sm) {
        IntervalText(interval95: ValueInterval(lower: 169, upper: 175), unit: UnitText(metric: .cadence))
        IntervalText(.plusMinus(17, unit: UnitText(metric: .groundContactTime), prefix: "Estimate"))
        IntervalText(.range(ValueInterval(lower: 6.8, upper: 8.9), unit: UnitText(metric: .verticalOscillation), fractionDigits: 1))
    }
    .padding(Spacing.lg)
    .background(ColorToken.surface)
}
#endif
#endif
