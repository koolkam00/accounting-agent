import SwiftUI

/// Placeholder watchOS app. The MVP only needs this target to compile; the remote, the live form page
/// and checkpoint haptics are v1.1 work behind `FeatureFlag.watchCompanion`.
@main
struct FormlineWatchApp: App {
    var body: some Scene {
        WindowGroup {
            Text("Formline")
                .font(.headline)
        }
    }
}
