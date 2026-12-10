import AppKit
import UniformTypeIdentifiers

/// Bounded in-memory cache of file-type icons keyed by lowercased path extension.
/// Avoids calling `NSWorkspace.shared.icon(forFile:)` (which hits disk + LaunchServices)
/// on every SwiftUI row render and selection toggle.
@MainActor
enum FileIconCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 128
        return c
    }()

    static func icon(for url: URL) -> NSImage {
        let ext = url.pathExtension.lowercased()
        let key = (ext.isEmpty ? "__data__" : ext) as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let type = ext.isEmpty ? UTType.data : (UTType(filenameExtension: ext) ?? UTType.data)
        let image = NSWorkspace.shared.icon(for: type)
        cache.setObject(image, forKey: key)
        return image
    }
}
