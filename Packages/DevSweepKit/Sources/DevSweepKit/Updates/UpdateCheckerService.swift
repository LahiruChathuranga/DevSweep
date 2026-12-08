import Foundation
import AppKit

public struct ReleaseInfo: Sendable, Equatable {
    public let tagName: String
    public let version: String
    public let htmlURL: URL
    public let body: String

    public init(tagName: String, version: String, htmlURL: URL, body: String) {
        self.tagName = tagName
        self.version = version
        self.htmlURL = htmlURL
        self.body = body
    }
}

public enum UpdateCheckResult: Sendable, Equatable {
    case upToDate(current: String)
    case updateAvailable(current: String, latest: ReleaseInfo)
    case failed(String)
}

/// Checks GitHub Releases for newer DevSweep versions only when explicitly invoked by the user.
/// Zero third-party dependencies and strict URL validation.
public enum UpdateCheckerService {
    public static let repoSlug = "LahiruChathuranga/DevSweep"

    public static var currentAppVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.1.0"
    }

    /// Compares two semantic version strings (e.g., "0.1.0" vs "0.2.0" or "v0.2.0").
    /// Returns true if `candidate` is strictly newer than `current`.
    public static func isNewerVersion(_ candidate: String, than current: String) -> Bool {
        let lhs = parseVersionComponents(candidate)
        let rhs = parseVersionComponents(current)
        let count = max(lhs.count, rhs.count)
        for i in 0..<count {
            let a = i < lhs.count ? lhs[i] : 0
            let b = i < rhs.count ? rhs[i] : 0
            if a != b { return a > b }
        }
        return false
    }

    private static func parseVersionComponents(_ version: String) -> [Int] {
        let cleaned = version
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "^[vV]", with: "", options: .regularExpression)
            .split(separator: "-")
            .first
            .map(String.init) ?? ""
        return cleaned.split(separator: ".").map { Int($0) ?? 0 }
    }

    public static func isTrustedReleaseURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https" else { return false }
        guard let host = url.host?.lowercased(), host == "github.com" else { return false }
        guard !url.pathComponents.contains("..") else { return false }
        return url.standardized.path.lowercased().hasPrefix("/\(repoSlug.lowercased())/")
    }

    public static func checkForUpdates(currentVersion: String = currentAppVersion) async -> UpdateCheckResult {
        guard let url = URL(string: "https://api.github.com/repos/\(repoSlug)/releases/latest") else {
            return .failed("Invalid update URL.")
        }

        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("DevSweep/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return .failed("GitHub API returned status \(http.statusCode).")
            }

            struct GitHubRelease: Decodable {
                let tag_name: String
                let html_url: String
                let body: String?
            }

            let decoded = try JSONDecoder().decode(GitHubRelease.self, from: data)
            let normalized = decoded.tag_name.replacingOccurrences(of: "^[vV]", with: "", options: .regularExpression)
            guard let releaseURL = URL(string: decoded.html_url), isTrustedReleaseURL(releaseURL) else {
                return .failed("Untrusted or invalid release URL.")
            }

            let info = ReleaseInfo(
                tagName: decoded.tag_name,
                version: normalized,
                htmlURL: releaseURL,
                body: decoded.body ?? ""
            )

            if isNewerVersion(normalized, than: currentVersion) {
                return .updateAvailable(current: currentVersion, latest: info)
            } else {
                return .upToDate(current: currentVersion)
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    @MainActor
    public static func presentUpdateCheckAlert() async {
        let result = await checkForUpdates()
        let alert = NSAlert()
        switch result {
        case .upToDate(let current):
            alert.alertStyle = .informational
            alert.messageText = "You're up to date!"
            alert.informativeText = "DevSweep v\(current) is the latest available version."
            alert.addButton(withTitle: "OK")
            alert.runModal()

        case .updateAvailable(let current, let latest):
            alert.alertStyle = .informational
            alert.messageText = "DevSweep v\(latest.version) is available"
            alert.informativeText = "You are currently running v\(current). Run `brew upgrade --cask devsweep` or open the GitHub Release page to download the latest DMG."
            alert.addButton(withTitle: "Download Update")
            alert.addButton(withTitle: "Later")
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.open(latest.htmlURL)
            }

        case .failed(let message):
            alert.alertStyle = .warning
            alert.messageText = "Couldn't Check for Updates"
            alert.informativeText = message
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }
}
