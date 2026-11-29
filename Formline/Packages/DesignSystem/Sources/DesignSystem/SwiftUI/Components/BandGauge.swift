#if canImport(SwiftUI)
import Core
import SwiftUI

/// A range bar: the band is a filled segment, the value is a tall marker, and an optional secondary band
/// is a bracket underneath. Captions spell out the same ranges in numbers.
///
/// Nothing depends on colour: the band is a block with a caption, the marker is a different shape that
/// stands taller than the bar, and the secondary band is a line with end ticks. VoiceOver reads the gauge as
/// one element, for example "Cadence, 172 steps per minute, typical band 162 to 180".
///
/// The bar always runs low to high from left to right, like a chart axis, whatever the layout direction.
public struct BandGauge: View {
    private let model: BandGaugeModel
    private let label: String

    @ScaledMetric(relativeTo: .body) private var trackHeight: CGFloat = Sizing.gaugeTrackHeight
    @ScaledMetric(relativeTo: .body) private var markerWidth: CGFloat = Sizing.gaugeMarkerWidth
    @ScaledMetric(relativeTo: .body) private var bracketHeight: CGFloat = 6
    @ScaledMetric(relativeTo: .footnote) private var legendWidth: CGFloat = 14

    /// - Parameter label: What the gauge measures, read by VoiceOver before the value (usually the metric name).
    public init(_ model: BandGaugeModel, label: String) {
        self.model = model
        self.label = label
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                bar
                if let fractions = model.secondaryFractions {
                    bracket(fractions)
                }
            }
            .environment(\.layoutDirection, .leftToRight)

            VStack(alignment: .leading, spacing: Spacing.xxs) {
                caption(model.primaryCaption) {
                    RoundedRectangle(cornerRadius: Radius.sm / 2, style: .continuous)
                        .fill(ColorToken.bandTypical)
                        .frame(width: legendWidth, height: legendWidth * 0.6)
                }
                if let secondaryCaption = model.secondaryCaption {
                    caption(secondaryCaption) {
                        BandBracketShape()
                            .stroke(ColorToken.textSecondary, style: bracketStroke)
                            .frame(width: legendWidth, height: legendWidth * 0.4)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(model.accessibilityValue)
    }

    private var markerHeight: CGFloat { trackHeight + 2 * Spacing.xs }
    private var haloedMarkerWidth: CGFloat { markerWidth + 2 * Sizing.gaugeMarkerHalo }

    private var bracketStroke: StrokeStyle {
        StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
    }

    /// The bar, the band segment and the value marker.
    private var bar: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let band = model.primaryFractions
            let bandWidth = max(Sizing.outlineWidth, CGFloat(band.upperBound - band.lowerBound) * width)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(ColorToken.surfaceRaised)
                    .frame(height: trackHeight)
                Rectangle()
                    .fill(ColorToken.bandTypical)
                    .frame(width: bandWidth, height: trackHeight)
                    .offset(x: CGFloat(band.lowerBound) * width)
                Capsule()
                    .strokeBorder(ColorToken.border, lineWidth: Sizing.outlineWidth)
                    .frame(height: trackHeight)
                if let fraction = model.valueFraction {
                    marker
                        .offset(x: markerOffset(fraction: fraction, width: width))
                        .motionSafeAnimation(value: fraction)
                }
            }
            .frame(width: width, height: markerHeight, alignment: .leading)
        }
        .frame(height: markerHeight)
    }

    /// A dark bar with a light halo, so it stands out both on the band and on the empty part of the bar.
    private var marker: some View {
        Capsule()
            .fill(ColorToken.textPrimary)
            .frame(width: markerWidth, height: markerHeight - 2 * Sizing.gaugeMarkerHalo)
            .padding(Sizing.gaugeMarkerHalo)
            .background(ColorToken.surfaceRaised, in: Capsule())
    }

    /// Leading edge of the marker so that its centre sits on the value, kept inside the bar.
    private func markerOffset(fraction: Double, width: CGFloat) -> CGFloat {
        let centred = CGFloat(fraction) * width - haloedMarkerWidth / 2
        return min(max(0, centred), max(0, width - haloedMarkerWidth))
    }

    /// The secondary band: a line with end ticks under the bar.
    private func bracket(_ fractions: ClosedRange<Double>) -> some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            BandBracketShape()
                .stroke(ColorToken.textSecondary, style: bracketStroke)
                .frame(width: max(2, CGFloat(fractions.upperBound - fractions.lowerBound) * width), height: bracketHeight)
                .offset(x: CGFloat(fractions.lowerBound) * width)
        }
        .frame(height: bracketHeight)
    }

    /// A caption with a small drawing of the part it describes, so the two can be matched by shape.
    private func caption<Legend: View>(_ text: String, @ViewBuilder legend: () -> Legend) -> some View {
        HStack(alignment: .center, spacing: Spacing.sm) {
            legend()
            Text(text)
                .font(.formline(.caption))
                .foregroundStyle(ColorToken.textSecondary)
        }
    }
}

/// A square bracket lying on its back: a tick down at each end joined along the bottom.
private struct BandBracketShape: Shape {
    // Explicitly nonisolated: `Shape` refines the main-actor `View`, but its drawing requirement is not isolated.
    nonisolated func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return path
    }
}

// Previews need Xcode's macro plugin. Builds without it can pass -DFORMLINE_NO_PREVIEWS.
#if DEBUG && !FORMLINE_NO_PREVIEWS
#Preview("BandGauge") {
    VStack(spacing: Spacing.lg) {
        Card {
            BandGauge(BandGaugeModel(value: 172, primaryBand: ValueInterval(lower: 162, upper: 180),
                                     unit: UnitText(metric: .cadence)),
                      label: "Cadence")
        }
        Card {
            BandGauge(BandGaugeModel(value: 31, primaryBand: ValueInterval(lower: 14, upper: 22), primarySource: .personal,
                                     secondaryBand: ValueInterval(lower: 10, upper: 25),
                                     unit: UnitText(metric: .footLandingDistance)),
                      label: "Foot landing distance")
        }
        Card {
            BandGauge(BandGaugeModel(value: nil, primaryBand: ValueInterval(lower: 3, upper: 12),
                                     unit: UnitText(metric: .trunkLean)),
                      label: "Trunk lean")
        }
    }
    .padding(Spacing.lg)
    .background(ColorToken.surface)
}

#Preview("BandGauge, dark at AX5") {
    Card {
        BandGauge(BandGaugeModel(value: 186, primaryBand: ValueInterval(lower: 166, upper: 176), primarySource: .personal,
                                 secondaryBand: ValueInterval(lower: 162, upper: 180), unit: UnitText(metric: .cadence)),
                  label: "Cadence")
    }
    .padding(Spacing.lg)
    .background(ColorToken.surface)
    .dynamicTypeSize(.accessibility5)
    .preferredColorScheme(.dark)
}
#endif
#endif
