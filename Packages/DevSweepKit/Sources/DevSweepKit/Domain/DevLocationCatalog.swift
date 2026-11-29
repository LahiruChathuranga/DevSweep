import Foundation

/// Fixed catalog of well-known development locations (read-only measurement in Phase 1).
/// Project-level artifacts such as node_modules are discovered later by dedicated scanners.
public enum DevLocationCatalog {
    public static let all: [DevLocation] = [
        // Xcode
        DevLocation(id: "xcode.derivedData", name: "DerivedData", category: .xcode,
                    relativePath: "Library/Developer/Xcode/DerivedData", reclaimClass: .regenerable,
                    summary: "Build products and indexes. Xcode regenerates them; the next build is slower.",
                    itemMode: .children),
        DevLocation(id: "xcode.deviceSupport", name: "iOS Device Support", category: .xcode,
                    relativePath: "Library/Developer/Xcode/iOS DeviceSupport", reclaimClass: .regenerable,
                    summary: "Debug symbols copied from devices. Re-created when a device is connected.",
                    itemMode: .children),
        DevLocation(id: "xcode.archives", name: "Archives", category: .xcode,
                    relativePath: "Library/Developer/Xcode/Archives", reclaimClass: .reviewRequired,
                    summary: "App archives. May be needed to symbolicate crashes of released builds.",
                    itemMode: .grandchildren, requiredPathExtension: "xcarchive"),
        DevLocation(id: "xcode.watchDeviceSupport", name: "watchOS Device Support", category: .xcode,
                    relativePath: "Library/Developer/Xcode/watchOS DeviceSupport", reclaimClass: .regenerable,
                    summary: "Debug symbols copied from paired watches. Re-created when needed.",
                    itemMode: .children),
        DevLocation(id: "xcode.spm", name: "Swift Package Manager Cache", category: .xcode,
                    relativePath: "Library/Caches/org.swift.swiftpm", reclaimClass: .regenerable,
                    summary: "Downloaded package repositories and artifacts. Re-fetched on demand."),
        DevLocation(id: "sim.coreSimulator", name: "Simulator Devices", category: .simulators,
                    relativePath: "Library/Developer/CoreSimulator/Devices", reclaimClass: .reviewRequired,
                    summary: "Simulator devices and the app data inside them."),

        // Node.js
        DevLocation(id: "node.npm", name: "npm Cache", category: .node,
                    relativePath: ".npm", reclaimClass: .regenerable,
                    summary: "Downloaded package tarballs. Re-downloaded when needed."),
        DevLocation(id: "node.yarn", name: "Yarn Cache", category: .node,
                    relativePath: "Library/Caches/Yarn", reclaimClass: .regenerable,
                    summary: "Yarn package cache."),
        DevLocation(id: "node.pnpm", name: "pnpm Store", category: .node,
                    relativePath: "Library/pnpm/store", reclaimClass: .reviewRequired,
                    summary: "Shared content store hard-linked into projects. Needs care before removal."),

        // Mobile toolchains
        DevLocation(id: "mobile.cocoapods", name: "CocoaPods Cache", category: .mobile,
                    relativePath: "Library/Caches/CocoaPods", reclaimClass: .regenerable,
                    summary: "Downloaded pod sources."),
        DevLocation(id: "mobile.gradle", name: "Gradle Caches", category: .mobile,
                    relativePath: ".gradle/caches", reclaimClass: .regenerable,
                    summary: "Downloaded dependencies and build caches. Re-downloaded on the next build."),
        DevLocation(id: "mobile.androidAVD", name: "Android Virtual Devices", category: .mobile,
                    relativePath: ".android/avd", reclaimClass: .reviewRequired,
                    summary: "Android emulator images and their data."),
        DevLocation(id: "mobile.pubCache", name: "Flutter/Dart Pub Cache", category: .mobile,
                    relativePath: ".pub-cache", reclaimClass: .regenerable,
                    summary: "Downloaded Dart and Flutter packages."),

        // Python
        DevLocation(id: "python.pip", name: "pip Cache", category: .python,
                    relativePath: "Library/Caches/pip", reclaimClass: .regenerable,
                    summary: "Downloaded Python wheels and sources."),

        // Docker
        DevLocation(id: "docker.data", name: "Docker Desktop Data", category: .docker,
                    relativePath: "Library/Containers/com.docker.docker/Data", reclaimClass: .reviewRequired,
                    summary: "Docker VM disk with images, containers and volumes."),

        // AI models
        DevLocation(id: "ai.ollama", name: "Ollama Models", category: .aiModels,
                    relativePath: ".ollama/models", reclaimClass: .reviewRequired,
                    summary: "Locally downloaded language models."),
        DevLocation(id: "ai.huggingface", name: "Hugging Face Cache", category: .aiModels,
                    relativePath: ".cache/huggingface", reclaimClass: .reviewRequired,
                    summary: "Downloaded models and datasets.")
    ]
}
