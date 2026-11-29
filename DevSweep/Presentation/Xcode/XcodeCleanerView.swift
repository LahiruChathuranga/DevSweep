import SwiftUI

struct XcodeCleanerView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var tab: Tab = .files

    enum Tab: String, CaseIterable, Identifiable {
        case files = "Build Files & Archives"
        case simulators = "Simulators"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Section", selection: $tab) {
                ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 420)
            .padding(.top, 12)

            switch tab {
            case .files:
                SmartScanView(
                    model: environment.xcodeScan,
                    title: "Xcode Cleaner",
                    introLines: [
                        ("hammer", "DerivedData, Device Support, Swift Package cache and old Archives."),
                        ("arrow.uturn.backward", "Everything here goes to the Trash, so you can put it back."),
                        ("exclamationmark.shield", "Archives are never preselected. Keep any you shipped to the App Store.")
                    ])
            case .simulators:
                SimulatorsView(model: environment.simulators)
            }
        }
        .navigationTitle("Xcode Cleaner")
    }
}
