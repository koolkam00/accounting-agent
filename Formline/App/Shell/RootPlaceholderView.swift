import SwiftUI

/// Temporary root screen: the product promise, plus a note when the app runs on simulated data.
/// Replaced by the real navigation once the feature screens exist.
struct RootPlaceholderView: View {
    let runtimeMode: RuntimeMode

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: "figure.run")
                    .font(.largeTitle)
                    .accessibilityHidden(true)

                Text(ProductCopy.name)
                    .font(.largeTitle.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)

                Text(ProductCopy.promise)
                    .font(.title3)
                    .multilineTextAlignment(.center)

                if runtimeMode == .simulated {
                    // Text and symbol together: the mode is never signalled by colour alone.
                    Label(ProductCopy.simulatedDataNotice, systemImage: "testtube.2")
                        .font(.footnote)
                        .accessibilityIdentifier(AccessibilityID.runtimeModeNotice)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(24)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(AccessibilityID.rootPlaceholder)
        }
    }
}

#Preview("Simulated") {
    RootPlaceholderView(runtimeMode: .simulated)
}

#Preview("Device") {
    RootPlaceholderView(runtimeMode: .device)
}
