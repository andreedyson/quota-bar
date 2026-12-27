import Foundation

/// The published Homebrew cask pins the version and digest separately from the archive.
public struct Release: Equatable, Sendable {
    public let version: String
    public let sha256: String

    public init?(cask: String) {
        guard let version = cask.firstMatch(of: #/(?m)^\s*version "([0-9]+\.[0-9]+\.[0-9]+)"\s*$/#),
              let digest = cask.firstMatch(of: #/(?m)^\s*sha256 "([0-9a-f]{64})"\s*$/#) else { return nil }
        self.version = String(version.1)
        self.sha256 = String(digest.1)
    }

    public func isNewer(than current: String) -> Bool {
        version.compare(current, options: .numeric) == .orderedDescending
    }
}
