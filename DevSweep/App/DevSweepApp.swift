import SwiftUI
import DevSweepKit

@main
struct DevSweepApp: App {
    @State private var environment = AppEnvironment.live()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(environment)
                .frame(minWidth: 1000, minHeight: 680)
        }
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1120, height: 740)
    }
}
