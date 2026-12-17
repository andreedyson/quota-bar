import Foundation

public struct StateFile: Sendable {
    public let url: URL

    public init(directory: URL) {
        url = directory.appendingPathComponent("state.json")
    }

    public static var standard: StateFile {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return StateFile(directory: base.appendingPathComponent("QuotaBar", isDirectory: true))
    }

    /// An unreadable file is moved aside, never overwritten.
    public func load() -> AppState {
        guard let data = try? Data(contentsOf: url) else { return .defaults }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let state = try? decoder.decode(AppState.self, from: data) {
            return state
        }
        let backup = url.deletingLastPathComponent()
            .appendingPathComponent("state.unreadable-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: url, to: backup)
        return .defaults
    }

    public func save(_ state: AppState) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(state).write(to: url, options: .atomic)
    }
}
