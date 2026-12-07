import Foundation

/// A build or dependency folder that tooling recreates, identified by name plus a marker file
/// that proves it belongs to a real project.
public struct ArtifactRule: Sendable, Equatable, Identifiable {
    public let id: String
    public let folderName: String
    /// Any of these files must sit next to the folder.
    public let siblingMarkers: [String]
    /// Or this file must be inside the folder (virtual environments).
    public let insideMarker: String?
    public let name: String
    public let category: StorageCategory
    public let summary: String

    public init(id: String, folderName: String, siblingMarkers: [String] = [], insideMarker: String? = nil,
                name: String, category: StorageCategory, summary: String) {
        self.id = id
        self.folderName = folderName
        self.siblingMarkers = siblingMarkers
        self.insideMarker = insideMarker
        self.name = name
        self.category = category
        self.summary = summary
    }

    /// Synthetic location so rules flow through the same scan and UI pipeline as fixed locations.
    public var location: DevLocation {
        DevLocation(id: id, name: name, category: category, relativePath: "",
                    reclaimClass: .regenerable, summary: summary, itemMode: .children)
    }

    /// Does `folder` (named `folderName`) satisfy this rule, given its siblings' names?
    func matches(folder: URL, siblingNames: Set<String>, fileSystem: FileSystemService) -> Bool {
        guard folder.lastPathComponent == folderName else { return false }
        if let insideMarker {
            return fileSystem.itemExists(at: folder.appendingPathComponent(insideMarker))
        }
        return siblingMarkers.contains { siblingNames.contains($0) }
    }
}

public enum ProjectArtifactRules {
    public static let all: [ArtifactRule] = [
        ArtifactRule(id: "project.node_modules", folderName: "node_modules", siblingMarkers: ["package.json"],
                     name: "node_modules", category: .node,
                     summary: "Installed JavaScript dependencies. Restore with npm, Yarn or pnpm install."),
        ArtifactRule(id: "project.next", folderName: ".next", siblingMarkers: ["package.json"],
                     name: "Next.js build cache", category: .node,
                     summary: "Next.js build output. Rebuilt on the next dev or build run."),
        ArtifactRule(id: "project.pods", folderName: "Pods", siblingMarkers: ["Podfile"],
                     name: "CocoaPods installs", category: .mobile,
                     summary: "Installed pods (iOS, React Native, Flutter). Restore with pod install."),
        ArtifactRule(id: "project.flutter.build", folderName: "build", siblingMarkers: ["pubspec.yaml"],
                     name: "Flutter build output", category: .mobile,
                     summary: "Flutter build artifacts. Rebuilt on the next flutter run or build."),
        ArtifactRule(id: "project.flutter.dartTool", folderName: ".dart_tool", siblingMarkers: ["pubspec.yaml"],
                     name: "Dart tool cache", category: .mobile,
                     summary: "Dart and Flutter tool state. Restored by flutter pub get."),
        ArtifactRule(id: "project.gradle.build", folderName: "build",
                     siblingMarkers: ["build.gradle", "build.gradle.kts"],
                     name: "Android/Gradle build output", category: .mobile,
                     summary: "Gradle and Android build outputs. Rebuilt by the next Gradle build."),
        ArtifactRule(id: "project.gradle.cache", folderName: ".gradle",
                     siblingMarkers: ["settings.gradle", "settings.gradle.kts"],
                     name: "Gradle project cache", category: .mobile,
                     summary: "Per-project Gradle cache. Re-created on the next build."),
        ArtifactRule(id: "project.swiftpm.build", folderName: ".build", siblingMarkers: ["Package.swift"],
                     name: "Swift package build folder", category: .xcode,
                     summary: "SwiftPM build products. Rebuilt on the next swift build."),
        ArtifactRule(id: "project.python.venv", folderName: ".venv", insideMarker: "pyvenv.cfg",
                     name: "Python virtual environments (.venv)", category: .python,
                     summary: "Recreate from your requirements file. Packages installed by hand are lost."),
        ArtifactRule(id: "project.python.venv2", folderName: "venv", insideMarker: "pyvenv.cfg",
                     name: "Python virtual environments (venv)", category: .python,
                     summary: "Recreate from your requirements file. Packages installed by hand are lost.")
    ]
}
