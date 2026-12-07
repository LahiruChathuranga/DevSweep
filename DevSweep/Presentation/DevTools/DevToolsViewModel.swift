import Foundation
import Observation
import DevSweepKit

/// Manages the project root folders scanned by Developer Tools alongside its scan/cleanup view model.
@MainActor
@Observable
final class DevToolsViewModel {
    let scan: SmartScanViewModel
    private(set) var roots: [URL] = []
    private(set) var rootError: String?

    private let rootsStore: any ScanRootsStoring

    init(scan: SmartScanViewModel, rootsStore: any ScanRootsStoring) {
        self.scan = scan
        self.rootsStore = rootsStore
        self.roots = rootsStore.roots()
    }

    func refreshRoots() {
        roots = rootsStore.roots()
    }

    func addRoot(_ url: URL) {
        rootError = nil
        do {
            try rootsStore.add(url)
            roots = rootsStore.roots()
        } catch let error as ScanRootError {
            rootError = Self.message(for: error)
        } catch {
            rootError = "That folder could not be added."
        }
    }

    func removeRoot(_ url: URL) {
        rootError = nil
        rootsStore.remove(url)
        roots = rootsStore.roots()
    }

    static func message(for error: ScanRootError) -> String {
        switch error {
        case .notADirectory: "Choose a folder, not a file."
        case .tooBroad: "Choose a specific project folder rather than your entire home folder or disk."
        case .insideLibrary: "Folders inside Library are protected and cannot be added as project roots."
        case .outsideAllowedLocations: "Choose a folder inside your home folder or on an external volume."
        }
    }
}
