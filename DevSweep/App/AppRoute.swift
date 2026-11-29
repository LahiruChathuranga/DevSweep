import SwiftUI

enum AppRoute: String, CaseIterable, Identifiable, Hashable {
    case overview, smartScan, xcode, developerTools, largeFiles, duplicates, history, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: "Overview"
        case .smartScan: "Smart Scan"
        case .xcode: "Xcode Cleaner"
        case .developerTools: "Developer Tools"
        case .largeFiles: "Large Files"
        case .duplicates: "Duplicates"
        case .history: "Cleanup History"
        case .settings: "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .overview: "chart.pie"
        case .smartScan: "sparkle.magnifyingglass"
        case .xcode: "hammer"
        case .developerTools: "terminal"
        case .largeFiles: "doc.zipper"
        case .duplicates: "square.on.square"
        case .history: "clock.arrow.circlepath"
        case .settings: "gearshape"
        }
    }

    /// Phase in which the screen becomes functional (shown honestly on placeholders).
    var plannedPhase: String {
        switch self {
        case .overview: "Phase 1"
        case .smartScan: "Phase 1–2"
        case .xcode: "Phase 2"
        case .developerTools, .largeFiles, .duplicates: "Phase 3"
        case .history, .settings: "Phase 4"
        }
    }
}
