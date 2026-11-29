#if canImport(SwiftUI)
import Core
import SwiftUI

/// One metric: its name, value and unit, the confidence badge every value carries, an optional status chip
/// and an optional "± band".
///
/// The row applies the honesty rules through `MetricRowModel`: a value that is not reported shows a dash,
/// and a low-confidence value keeps its number but gets no status chip. VoiceOver reads the row as one
/// element: the name as the label and everything else, units spelled out, as the value.
///
/// At accessibility text sizes the value moves below the name instead of sitting beside it.
public struct MetricRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private let model: MetricRowModel

    /// A row from a prepared model (use this for values formatted by the metrics presenter).
    public init(_ model: MetricRowModel) {
        self.model = model
    }

    /// Numeric convenience; see `MetricRowModel.init(name:value:unit:fractionDigits:confidence:status:bandSource:interval:)`.
    public init(name: String, value: Double?, unit: UnitText, fractionDigits: Int = 0, confidence: ConfidenceTier,
                status: BandStatus? = nil, bandSource: BandSource = .population, interval: IntervalTextModel? = nil) {
        model = MetricRowModel(name: name, value: value, unit: unit, fractionDigits: fractionDigits, confidence: confidence,
                               status: status, bandSource: bandSource, interval: interval)
    }

    public var body: some View {
        AdaptiveStack(verticalAlignment: .top, spacing: Spacing.md) {
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Text(model.name)
                    .font(.formline(.headline))
                    .foregroundStyle(ColorToken.textPrimary)
                FittingStack {
                    ConfidenceBadge(model.displayedConfidence)
                    if let status = model.displayedStatus {
                        StatusChip(status, source: model.bandSource)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: dynamicTypeSize.isAccessibilitySize ? .leading : .trailing, spacing: Spacing.xxs) {
                // "8°" and "18% leg length" are written closed up, "172 spm" with a space (as Core's UnitFormat does).
                FittingStack(verticalAlignment: .firstTextBaseline, spacing: model.attachesUnitToValue ? 0 : Spacing.xs) {
                    Text(model.displayedValueText)
                        .font(.formline(.metricValue))
                        .foregroundStyle(ColorToken.textPrimary)
                    if !model.displayedUnitText.isEmpty {
                        Text(model.displayedUnitText)
                            .font(.formline(.metricUnit))
                            .foregroundStyle(ColorToken.textSecondary)
                    }
                }
                if let interval = model.displayedInterval {
                    IntervalText(interval)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.accessibilityLabel)
        .accessibilityValue(model.accessibilityValue)
    }
}

// Previews need Xcode's macro plugin. Builds without it can pass -DFORMLINE_NO_PREVIEWS.
#if DEBUG && !FORMLINE_NO_PREVIEWS
#Preview("MetricRow") {
    VStack(spacing: Spacing.lg) {
        Card {
            MetricRow(name: "Cadence", value: 172, unit: UnitText(metric: .cadence), confidence: .high, status: .typical,
                      interval: .plusMinus(3, unit: UnitText(metric: .cadence)))
        }
        Card {
            MetricRow(name: "Foot landing distance", value: 31, unit: UnitText(metric: .footLandingDistance),
                      confidence: .medium, status: .outside)
        }
        Card {
            MetricRow(name: "Ground contact time", value: 240, unit: UnitText(metric: .groundContactTime), confidence: .low,
                      status: .watch, interval: .plusMinus(17, unit: UnitText(metric: .groundContactTime), prefix: "Estimate"))
        }
        Card {
            MetricRow(name: "Foot strike", value: nil, unit: UnitText(metric: .footStrikeAngle), confidence: .notReported)
        }
    }
    .padding(Spacing.lg)
    .background(ColorToken.surface)
}

#Preview("MetricRow, dark at AX5") {
    Card {
        MetricRow(name: "Cadence", value: 172, unit: UnitText(metric: .cadence), confidence: .high, status: .typical,
                  interval: .plusMinus(3, unit: UnitText(metric: .cadence)))
    }
    .padding(Spacing.lg)
    .background(ColorToken.surface)
    .dynamicTypeSize(.accessibility5)
    .preferredColorScheme(.dark)
}
#endif
#endif
