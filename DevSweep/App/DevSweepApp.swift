import SwiftUI
import DevSweepKit

@main
struct DevSweepApp: App {
    @State private var environment = AppEnvironment.live()

    var body: some Scene {
        WindowGroup(id: "main") {
            RootView()
                .environment(environment)
                .frame(minWidth: 1040, minHeight: 700)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 760)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") {
                    environment.updater.checkForUpdates()
                }
                .disabled(!environment.updater.canCheckForUpdates)
            }
        }

        MenuBarExtra(isInserted: Bindable(environment.settings).showMenuBarExtra) {
            MenuBarView()
                .environment(environment)
        } label: {
            let snapshot = environment.currentWidgetSnapshot()
            HStack(spacing: 4) {
                Image(systemName: snapshot.healthLevel == .healthy ? "internaldrive" : "exclamationmark.triangle.fill")
                if snapshot.availableBytes > 0 {
                    Text(ByteFormat.string(snapshot.availableBytes))
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}
