import SwiftUI

struct XcodeCleanerView: View {
    @Environment(AppEnvironment.self) private var environment
    @Binding var tab: Tab

    enum Tab: String, CaseIterable, Identifiable {
        case files = "Build Files & Archives"
        case simulators = "Simulators"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            StudioPaneHeader(
                "Xcode Cleaner",
                dotColor: tab == .files ? .blue : .cyan,
                badge: headerBadge
            ) {
                Picker("Section", selection: $tab) {
                    ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 280)
            }

            switch tab {
            case .files:
                SmartScanView(
                    model: environment.xcodeScan,
                    title: "Xcode Cleaner",
                    showPaneHeader: false,
                    introLines: [
                        ("hammer", "DerivedData, Device Support, Swift Package cache and old Archives."),
                        ("arrow.uturn.backward", "Everything here goes to the Trash, so you can put it back."),
                        ("exclamationmark.shield", "Archives are never preselected. Keep any you shipped to the App Store.")
                    ])
            case .simulators:
                SimulatorsView(model: environment.simulators)
            }
        }
    }

    private var headerBadge: String? {
        switch tab {
        case .files:
            return environment.xcodeScan.totalBytes > 0 ? ByteFormat.string(environment.xcodeScan.totalBytes) : nil
        case .simulators:
            let total = environment.simulators.totalDeviceBytes + environment.simulators.runtimeBytes
            return total > 0 ? ByteFormat.string(total) : nil
        }
    }
}
