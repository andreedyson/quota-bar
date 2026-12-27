import AppKit
import QuotaBarCore
import SwiftUI

enum Readout {
    static func percent(_ fraction: Double?) -> String {
        fraction.map { "\(Int(($0 * 100).rounded()))%" } ?? "—"
    }

    static func speed(_ bytes: Double?, short: Bool = false) -> String {
        guard let bytes else { return "—" }
        let scale = bytes >= 1e9 ? 1e9 : bytes >= 1e6 ? 1e6 : 1e3
        let suffix = scale == 1e9 ? "G" : scale == 1e6 ? "M" : "K"
        let number = (bytes / scale).formatted(.number.precision(.fractionLength(0...(bytes < 10 * scale ? 1 : 0))))
        return number + (short ? suffix : " \(suffix)B/s")
    }

    static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

struct ResourcePanel: View {
    let store: AppStore
    let monitor: MacMonitor
    @ViewState private var showMemory = false
    @ViewState private var showApps = false
    @ViewState private var storage = StorageScan()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 18) {
                meter("CPU", monitor.cpu, detail: "\(ProcessInfo.processInfo.activeProcessorCount) cores")
                meter("RAM", monitor.ram?.fraction, detail: monitor.ram.map {
                    String(format: "%.1f / %.0f GB", Double($0.used) / 1073741824, Double($0.total) / 1073741824)
                } ?? "—", warning: (monitor.pressure ?? 0) >= 2)
                .help("Memory pressure: \(monitor.memoryDetail)")
                meter("Storage", monitor.disk?.fraction, detail: monitor.disk.map {
                    "\(Readout.size($0.used)) used · \(Readout.size($0.free)) free"
                } ?? "—", warning: (monitor.disk?.free ?? .max) < Int64(store.settings.diskWarningGB) * 1_000_000_000)
                .help(monitor.disk.map { "\(Readout.size($0.used)) used of \(Readout.size($0.total))" } ?? "Unavailable")
            }
            HStack(spacing: 12) {
                Label(Readout.speed(monitor.traffic?.down), systemImage: "arrow.down")
                Label(Readout.speed(monitor.traffic?.up), systemImage: "arrow.up")
                Spacer()
                Text("Memory pressure · \(monitor.memoryDetail)")
                    .foregroundStyle((monitor.pressure ?? 0) >= 2 ? Color.warning : .secondary)
            }
            .labelStyle(TightLabel())
            if monitor.battery != nil {
                HStack(spacing: 12) {
                    if let cycles = monitor.health.cycles { Text("\(cycles) cycles") }
                    if let maximum = monitor.health.maximum { Text("~\(maximum)% max capacity") }
                    Spacer()
                    if let time = monitor.health.remaining {
                        Text("~\(TimeText.compact(time)) left")
                    } else if monitor.battery?.isPluggedIn == true {
                        Text(monitor.battery?.isCharging == true ? "Charging" : "On power")
                    } else { Text("Time unavailable") }
                }
                .foregroundStyle(.secondary)
            }
            HStack {
                Button(showApps ? "Hide Processes" : "Top Processes") { showApps.toggle() }
                Button(storage.task == nil ? "Scan Developer Storage…" : "Cancel Scan") {
                    if let task = storage.task { task.cancel() } else { storage.choose() }
                }
                Spacer()
                Menu {
                    Picker("Warn when less than", selection: Binding(
                        get: { store.settings.diskWarningGB }, set: { store.settings.diskWarningGB = $0 }
                    )) {
                        ForEach([0, 5, 10, 20, 50, 100], id: \.self) { gb in
                            Text(gb == 0 ? "Off" : "\(gb) GB free").tag(gb)
                        }
                    }
                } label: {
                    Text(store.settings.diskWarningGB == 0 ? "Disk alert off" : "Warn at \(store.settings.diskWarningGB) GB")
                }
                .menuStyle(.button)
                .fixedSize()
            }
            .buttonStyle(ChipButtonStyle())
            if showApps {
                HStack {
                    Text(showMemory ? "Resident memory · includes shared pages" : "CPU · 100% per core").foregroundStyle(.secondary)
                    Spacer()
                    Picker("Sort by", selection: $showMemory) {
                        Text("CPU").tag(false)
                        Text("RAM").tag(true)
                    }.labelsHidden().pickerStyle(.segmented).controlSize(.mini).frame(width: 100)
                }
                let sorted = monitor.processes.sorted { showMemory ? $0.bytes > $1.bytes : $0.cpu > $1.cpu }
                if sorted.isEmpty { Text("Waiting for process data…").foregroundStyle(.secondary) }
                ForEach(sorted.prefix(5), id: \.name) { process in
                    HStack {
                        Text(process.name).lineLimit(1)
                        Spacer()
                        Text(String(format: "%.1f%%", process.cpu)).frame(width: 66, alignment: .trailing)
                        Text(Readout.size(process.bytes)).frame(width: 86, alignment: .trailing)
                    }
                }
            }
            if storage.task != nil { ProgressView().controlSize(.small) }
            if let result = storage.result {
                HStack {
                    Text(result.items.isEmpty ? "No matching folders" : "Allocated space · click to reveal in Finder")
                    Spacer()
                    Button("Dismiss") { storage.result = nil }.buttonStyle(.plain)
                }.foregroundStyle(.secondary)
                if result.incomplete { Text("Some folders were inaccessible. Sizes may be incomplete.").foregroundStyle(Color.warning) }
                ForEach(result.items) { item in
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([item.url])
                    } label: {
                        HStack {
                            Text(item.url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                                .lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(Readout.size(item.bytes)).fixedSize()
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).help(item.url.path)
                }
            }
        }
        .font(.system(size: 11)).monospacedDigit()
        .onDisappear { storage.task?.cancel() }
    }

    private func meter(_ title: String, _ fraction: Double?, detail: String, warning: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title).foregroundStyle(.secondary)
                Spacer()
                Text(Readout.percent(fraction)).fontWeight(.semibold)
            }
            Capsule().fill(.white.opacity(0.12)).frame(height: 5)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Capsule().fill(warning ? Color.warning : ProviderAccent.emerald.color)
                            .frame(width: proxy.size.width * (fraction ?? 0))
                    }
                }
            Text(detail).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.78)
        }.accessibilityElement(children: .combine)
    }
}

@MainActor @Observable
private final class StorageScan {
    var task: Task<Void, Never>?
    var result: DeveloperStorage?

    func choose() {
        let panel = NSOpenPanel()
        panel.message = "Choose a project folder to find node_modules. QuotaBar also checks Xcode and Docker storage. Nothing will be deleted."
        panel.prompt = "Scan"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Developer")
        NSApp.activate()
        guard panel.runModal() == .OK, let projects = panel.url else { return }
        result = nil
        let work = Task.detached(priority: .utility) {
            var scan = DeveloperStorage()
            try scan.scan(home: FileManager.default.homeDirectoryForCurrentUser, projects: projects)
            return scan
        }
        task = Task {
            defer { task = nil }
            result = await withTaskCancellationHandler {
                try? await work.value
            } onCancel: { work.cancel() }
        }
    }
}
