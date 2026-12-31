import Foundation
import Observation
import QuotaBarCore

/// Keeps live providers current by asking each tool's own usage command.
/// The tools use their existing sign-in; QuotaBar never reads a token. None of these calls use quota.
@MainActor @Observable
final class UsageSync {
    struct Status: Equatable {
        var isRunning = false
        var lastAttempt = Date.distantPast
        var error: LiveUsageError?
        /// Login behind the last reading. Kept in memory only, never written to the state file.
        var account: String?
    }

    private var statuses: [UUID: Status] = [:]

    var isBusy: Bool { statuses.values.contains(where: \.isRunning) }
    func status(of id: UUID) -> Status { statuses[id] ?? Status() }
    func reset(_ id: UUID) { statuses[id] = nil }
    func setPreview(account: String, for id: UUID) { statuses[id, default: Status()].account = account }

    func retryMissing(store: AppStore) {
        for provider in store.providers where provider.isEnabled && provider.updatedAt == nil && provider.source != nil {
            refresh(provider, store: store)
        }
    }

    func setPreviewUnavailable(for id: UUID) {
        statuses[id] = Status(error: .notInstalled)
    }

    func tick(store: AppStore, isVisible: Bool) {
        for provider in store.providers where provider.isEnabled && provider.source != nil {
            let justReset = WindowKind.allCases.contains { provider[$0]?.hasReset(at: store.now) == true }
            let interval: TimeInterval = isVisible || justReset ? 60 : 300
            if store.now.timeIntervalSince(status(of: provider.id).lastAttempt) >= interval {
                refresh(provider, store: store)
            }
        }
    }

    func refresh(_ provider: Provider, store: AppStore) {
        guard let source = provider.source, !status(of: provider.id).isRunning else { return }
        let id = provider.id
        statuses[id, default: Status()].isRunning = true
        statuses[id]?.lastAttempt = Date()
        Task {
            let result = await Self.fetch(source)
            // The source may have been changed or removed while the tool was running.
            guard store.providers.first(where: { $0.id == id })?.source == source else { return }
            statuses[id]?.isRunning = false
            switch result {
            case .success(let usage):
                statuses[id]?.error = nil
                statuses[id]?.account = usage.account
                store.apply(usage, to: id)
            case .failure(let error):
                statuses[id]?.error = error
            }
        }
    }

    /// Every Claude login on this Mac, plus Codex and Antigravity.
    static func availableSources(including current: UsageSource?) -> [UsageSource] {
        let folders = (try? FileManager.default.contentsOfDirectory(atPath: NSHomeDirectory())) ?? []
        let logins = folders.filter { $0.hasPrefix(".claude-") }.sorted()
            .map { UsageSource.claude(configDirectory: "~/\($0)") }
        var all = [.claude(configDirectory: nil)] + logins + [.codex, .antigravity]
        if let current, !all.contains(current) { all.append(current) }
        return all
    }

    // MARK: Fetching

    private nonisolated static func fetch(_ source: UsageSource) async -> Result<LiveUsage, LiveUsageError> {
        do {
            switch source {
            case .claude(let directory):
                var extra: [String: String] = [:]
                if let directory { extra["CLAUDE_CONFIG_DIR"] = (directory as NSString).expandingTildeInPath }
                let data = try await output(
                    "claude", ["-p", "/usage", "--output-format", "json", "--no-session-persistence", "--strict-mcp-config",
                     // A background check must not trigger the user's own hooks.
                     "--settings", #"{"disableAllHooks":true}"#],
                    extra: extra)
                return .success(try LiveUsageParser.claude(data, now: Date()))
            case .codex:
                let input = """
                {"id":1,"method":"initialize","params":{"clientInfo":{"name":"quotabar","title":"QuotaBar","version":"1.0"}}}
                {"method":"initialized"}
                {"id":2,"method":"account/rateLimits/read"}

                """
                return .success(try LiveUsageParser.codex(try await output("codex", ["app-server"], input: input) {
                    struct Message: Decodable { var id: Int? }
                    return (try? JSONDecoder().decode(Message.self, from: Data($0.utf8)))?.id == 2
                }))
            case .antigravity:
                // Only the log names the account, so this run gets its own log and deletes it afterwards.
                let log = FileManager.default.temporaryDirectory.appendingPathComponent("quotabar-agy-\(UUID().uuidString).log")
                defer { try? FileManager.default.removeItem(at: log) }
                let data = try await output("agy", ["--log-file", log.path, "usage", "--json"])
                var usage = try LiveUsageParser.antigravity(data)
                usage.account = (try? String(contentsOf: log, encoding: .utf8)).flatMap(LiveUsageParser.antigravityAccount)
                return .success(usage)
            }
        } catch {
            return .failure(error as? LiveUsageError ?? .failed)
        }
    }

    private nonisolated static func output(
        _ tool: String, _ arguments: [String], extra: [String: String] = [:], input: String? = nil,
        until: (@Sendable (String) -> Bool)? = nil
    ) async throws -> Data {
        // Apps opened from Finder do not get the shell's PATH.
        let home = NSHomeDirectory()
        var folders = ["\(home)/.local/bin", "\(home)/.gemini/bin", "/opt/homebrew/bin", "/usr/local/bin",
                       "\(home)/.npm-global/bin", "\(home)/.volta/bin", "\(home)/.bun/bin", "\(home)/.antigravity/antigravity/bin"]
        if tool == "codex" {
            folders += ["\(home)/.codex/packages/standalone/current/bin", "/Applications/Codex.app/Contents/Resources"]
        }
        guard let path = folders.map({ "\($0)/\(tool)" }).first(where: FileManager.default.isExecutableFile(atPath:))
        else { throw LiveUsageError.notInstalled }
        var environment = [
            "HOME": home, "USER": NSUserName(), "TMPDIR": NSTemporaryDirectory(), "LANG": "en_US.UTF-8",
            "PATH": (folders + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]).joined(separator: ":"),
        ]
        environment.merge(extra) { $1 }
        let result = await Command.run(
            path, arguments, environment: environment, input: input, timeout: 30, until: until)
        guard result.status == 0 else { throw LiveUsageError.failed }
        return Data(result.output.utf8)
    }
}
