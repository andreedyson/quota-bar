import Foundation

/// Reads allocated size (important for sparse Docker images). Never follows symlinks.
public struct DeveloperStorage: Sendable {
    public struct Item: Sendable, Identifiable {
        public let url: URL
        public let bytes: Int64
        public var id: URL { url }
    }

    public private(set) var items = [Item]()
    public private(set) var incomplete = false

    public init() {}

    public mutating func scan(home: URL, projects: URL?) throws {
        let manager = FileManager.default
        let targets = [
            "Library/Developer/Xcode/DerivedData", "Library/Developer/Xcode/Archives",
            "Library/Developer/CoreSimulator/Devices", "Library/Caches/com.apple.dt.Xcode",
            "Library/Containers/com.docker.docker/Data/vms", ".docker/desktop/vms"
        ]
        let known = Set(targets.map { home.appendingPathComponent($0) }.filter { manager.fileExists(atPath: $0.path) })
        var folders = Array(known)
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey]
        var skipped = false
        func walk(_ root: URL, findingModules: Bool) throws -> Int64 {
            guard (try? root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
                  let entries = manager.enumerator(at: root, includingPropertiesForKeys: Array(keys),
                    options: findingModules ? [.skipsHiddenFiles, .skipsPackageDescendants] : [],
                    errorHandler: { _, _ in skipped = true; return true }) else { skipped = true; return 0 }
            var bytes: Int64 = 0
            for case let url as URL in entries {
                try Task.checkCancellation()
                guard let values = try? url.resourceValues(forKeys: keys) else { skipped = true; continue }
                guard values.isSymbolicLink != true else { continue }
                if findingModules {
                    if values.isDirectory == true && url.lastPathComponent == "node_modules" {
                        folders.append(url)
                        entries.skipDescendants()
                    } else if values.isDirectory == true && known.contains(url) {
                        entries.skipDescendants()
                    }
                } else if values.isDirectory == false {
                    bytes += Int64(values.totalFileAllocatedSize ?? 0)
                }
            }
            return bytes
        }
        if let projects {
            if projects.lastPathComponent == "node_modules" { folders.append(projects) }
            else { _ = try walk(projects, findingModules: true) }
        }
        items = try Set(folders).map { Item(url: $0, bytes: try walk($0, findingModules: false)) }
            .sorted { $0.bytes > $1.bytes }
        incomplete = skipped
    }
}
