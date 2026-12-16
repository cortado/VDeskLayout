// Update check: asks GitHub once a day for the latest public release and reports it if it is newer.
// One anonymous HTTPS GET to api.github.com; nothing about the user or the Mac is sent. Never installs.

import Foundation

/// A dotted version number ("v2.10.0", "2.1"); anything after "-" is ignored.
public struct AppVersion: Comparable, Sendable {
    let parts: [Int]

    public init(_ text: String) {
        let core = text.trimmingCharacters(in: .whitespaces).drop { $0 == "v" || $0 == "V" }
            .split(separator: "-").first.map(String.init) ?? ""
        var parts = core.split(separator: ".").map { Int($0) ?? 0 }
        while parts.last == 0 { parts.removeLast() }
        self.parts = parts
    }

    public static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        for i in 0..<max(lhs.parts.count, rhs.parts.count) {
            let l = i < lhs.parts.count ? lhs.parts[i] : 0
            let r = i < rhs.parts.count ? rhs.parts[i] : 0
            if l != r { return l < r }
        }
        return false
    }
}

public struct ReleaseInfo: Equatable, Sendable {
    public var version: String
    public var url: URL
}

public enum UpdateCheck {
    public static let latestReleaseURL = URL(string: "https://api.github.com/repos/cortado/VDeskLayout/releases/latest")!
    public static let interval: TimeInterval = 86_400

    public static func isDue(lastCheck: Date?, now: Date = Date()) -> Bool {
        guard let lastCheck else { return true }
        return now.timeIntervalSince(lastCheck) >= interval
    }

    /// The latest published release if it is newer than `current`; nil when not, or on any error.
    public static func newerRelease(than current: String,
                                    fetch: @Sendable () async throws -> Data = fetchLatest) async -> ReleaseInfo? {
        struct Release: Decodable {
            let tag_name: String
            let html_url: URL
            let draft: Bool?
            let prerelease: Bool?
        }
        guard let data = try? await fetch(),
              let release = try? JSONDecoder().decode(Release.self, from: data),
              release.draft != true, release.prerelease != true,
              AppVersion(release.tag_name) > AppVersion(current) else { return nil }
        let version = release.tag_name.hasPrefix("v") ? String(release.tag_name.dropFirst()) : release.tag_name
        return ReleaseInfo(version: version, url: release.html_url)
    }

    @Sendable public static func fetchLatest() async throws -> Data {
        var request = URLRequest(url: latestReleaseURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("VDeskLayout", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }
}
