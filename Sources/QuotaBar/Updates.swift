import AppKit
import CryptoKit
import Observation
import QuotaBarCore
import SwiftUI

@MainActor @Observable
final class Updates {
    static let shared = Updates()
    private let session = URLSession(configuration: .ephemeral)
    private let fileManager = FileManager.default
    let installed = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    private(set) var release: Release?
    private(set) var status: String?
    private(set) var busy = false
    private(set) var installedUpdate = false
    private var lastCheck = UserDefaults.standard.object(forKey: "lastUpdateCheck") as? Date ?? Date.distantPast

    func dismiss() { status = nil; release = nil }

    func checkIfDue(enabled: Bool, now: Date) {
        if enabled && now.timeIntervalSince(lastCheck) >= 86400 { check(automatic: true) }
    }

    func check(automatic: Bool = false) {
        guard !busy, !installedUpdate else { return }
        lastCheck = Date()
        UserDefaults.standard.set(lastCheck, forKey: "lastUpdateCheck")
        busy = true
        status = automatic ? nil : "Checking for updates…"
        Task {
            defer { busy = false }
            do {
                let url = URL(string: "https://raw.githubusercontent.com/andreedyson/homebrew-tap/HEAD/Casks/quotabar.rb")!
                let (data, response) = try await session.data(from: url)
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                      let latest = Release(cask: String(decoding: data, as: UTF8.self)) else {
                    throw URLError(.badServerResponse)
                }
                release = latest.isNewer(than: installed) ? latest : nil
                status = !automatic && release == nil ? "Up to date · \(installed)" : nil
            } catch { status = automatic ? nil : "Couldn’t check for updates. Try again." }
        }
    }

    func install(_ target: Release) {
        guard !busy, target == release, target.isNewer(than: installed) else { return }
        let app = Bundle.main.bundleURL
        let applications = fileManager.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask])
        guard app.lastPathComponent == "QuotaBar.app",
              applications.contains(where: { $0.standardizedFileURL.path == app.deletingLastPathComponent().standardizedFileURL.path })
        else {
            status = "Move QuotaBar to Applications to install updates."
            return
        }
        busy = true
        status = "Installing \(target.version)…"
        Task {
            defer { busy = false }
            do {
                let brew = "/opt/homebrew/bin/brew"
                if fileManager.fileExists(atPath: "/opt/homebrew/Caskroom/quotabar"), app.path == "/Applications/QuotaBar.app" {
                    let result = await Command.run(brew, ["upgrade", "--cask", "andreedyson/tap/quotabar"], timeout: 300)
                    guard result.status == 0, Self.version(at: app) == target.version else {
                        status = "Homebrew couldn’t upgrade. Try brew upgrade --cask quotabar."
                        return
                    }
                } else {
                    try await replace(app, with: target)
                }
                installedUpdate = true
                release = nil
                status = "Installed \(target.version). Quit and reopen QuotaBar."
            } catch { status = "Update failed. Download the release manually." }
        }
    }

    private static func version(at app: URL) -> String? {
        let url = app.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: url),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier else { return nil }
        return info["CFBundleShortVersionString"] as? String
    }

    private func replace(_ app: URL, with target: Release) async throws {
        let url = URL(string: "https://github.com/andreedyson/quota-bar/releases/download/v\(target.version)/QuotaBar-macos-arm64.zip")!
        let (archive, response) = try await session.download(from: url)
        defer { try? fileManager.removeItem(at: archive) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        try await installArchive(archive, replacing: app, target: target)
    }

    func installArchive(_ archive: URL, replacing app: URL, target: Release) async throws {
        let digest = try await Task.detached(priority: .utility) {
            SHA256.hash(data: try Data(contentsOf: archive, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
        }.value
        guard digest == target.sha256 else { throw URLError(.cannotDecodeContentData) }
        let work = try fileManager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? fileManager.removeItem(at: work) }
        let candidate = work.appendingPathComponent("QuotaBar.app")
        guard await Command.run("/usr/bin/ditto", ["-x", "-k", archive.path, work.path], timeout: 60).status == 0,
              Self.version(at: candidate) == target.version,
              await Command.run("/usr/bin/codesign", ["--verify", "--strict", candidate.path], timeout: 30).status == 0
        else { throw URLError(.cannotDecodeContentData) }
        _ = try fileManager.replaceItemAt(app, withItemAt: candidate, options: .usingNewMetadataOnly)
    }
}

struct UpdateMenu: View {
    let store: AppStore
    let updates = Updates.shared
    var body: some View {
        Menu("Software Update") {
            Text("QuotaBar \(updates.installed)")
            Toggle("Check Daily via GitHub", isOn: Binding(
                get: { store.settings.autoUpdates },
                set: { enabled in
                    store.settings.autoUpdates = enabled
                    updates.checkIfDue(enabled: enabled, now: Date())
                }))
            Button("Check Now") { updates.check() }.disabled(updates.busy || updates.installedUpdate)
            if let release = updates.release {
                Button("Install \(release.version)") { updates.install(release) }.disabled(updates.busy)
            }
            if let status = updates.status { Text(status) }
            Link("View Releases", destination: URL(string: "https://github.com/andreedyson/quota-bar/releases")!)
        }
    }
}
