import SwiftUI

/// Formline's entry point. The real scenes arrive with the feature work; for now the app shows a
/// placeholder root so the project, the tests and CI have something to launch.
@main
struct FormlineApp: App {
    /// Decided once per launch and passed down. Views never read process state themselves.
    private let runtimeMode: RuntimeMode

    init() {
        runtimeMode = RuntimeMode.current()
    }

    var body: some Scene {
        WindowGroup {
            RootPlaceholderView(runtimeMode: runtimeMode)
        }
    }
}
