import Foundation

/// Additional package isolation above Sparkle's signed-feed/archive checks.
/// The feed is specific to the running binary architecture.
public struct UpdatePolicy: Sendable {
    public let feedURL: URL
    public let currentBuild: UInt64
    public let architecture: String

    public init?(feed: String, publicKey: String, build: String, architecture: String) {
        guard Self.validBuild(build) != nil,
              let currentBuild = Self.validBuild(build),
              architecture == "arm64" || architecture == "x86_64",
              let key = Data(base64Encoded: publicKey), key.count == 32,
              let url = Self.secureURL(feed),
              url.lastPathComponent == "appcast-\(architecture).xml" else { return nil }
        self.feedURL = url
        self.currentBuild = currentBuild
        self.architecture = architecture
    }

    public func accepts(build: String, fileURL: URL?, contentLength: UInt64) -> Bool {
        guard let next = Self.validBuild(build), next > currentBuild,
              let fileURL, let url = Self.secureURL(fileURL.absoluteString),
              contentLength > 0 else { return false }
        return url.lastPathComponent.hasSuffix("-\(architecture).dmg")
            || url.lastPathComponent.hasSuffix("-\(architecture).zip")
    }

    private static func validBuild(_ value: String) -> UInt64? {
        guard let n = UInt64(value), n > 0, String(n) == value else { return nil }
        return n
    }

    private static func secureURL(_ value: String) -> URL? {
        guard let parts = URLComponents(string: value), parts.scheme == "https",
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil else { return nil }
        return parts.url
    }
}
