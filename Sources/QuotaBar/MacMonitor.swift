import Foundation
import IOKit.ps
import Observation
import QuotaBarCore

/// Sleep, thermal, battery and load state of this Mac, plus the two ways to keep it awake.
@MainActor @Observable
final class MacMonitor {
    enum Preset: String, CaseIterable {
        case oneHour = "1h", threeHours = "3h", untilReset = "Until 5h Reset", indefinite = "Indefinite"
    }

    private(set) var thermal = ThermalLevel.nominal
    private(set) var battery: Battery?
    private(set) var load = 0.0
    private(set) var chipTemperature: Double?
    private(set) var batteryTemperature: Double?
    /// Busy app, full memory or low disk. Empty when all is well.
    private(set) var notes: [String] = []
    private(set) var cpu: Double?
    private(set) var ram: Capacity?
    private(set) var disk: Capacity?
    private(set) var traffic: Traffic?
    private(set) var pressure: Int32?
    private(set) var health = BatteryDetails()
    private(set) var processes = [ProcessUsage]()
    @ObservationIgnored private var previousCPU: CPUTicks?
    @ObservationIgnored private var previousNetwork: NetworkSample?
    @ObservationIgnored private var lastDisk = Date.distantPast
    @ObservationIgnored private var lastMetrics = Date.distantPast
    @ObservationIgnored private var readingProcesses = false
    var memoryDetail: String {
        guard let pressure else { return "Unknown" }
        return pressure >= 4 ? "Critical" : pressure >= 2 ? "High" : "Normal"
    }
    private(set) var isSleepDisabled = false
    private(set) var isChangingLidMode = false
    private(set) var lidModeError: String?
    private(set) var isSoftAwake = false
    private(set) var softAwakeEndsAt: Date?
    private(set) var activePreset: Preset?
    /// Shown after the safeguard switched Soft Awake off by itself.
    private(set) var safeguardNote: String?
    var lastPreset = Preset.oneHour

    @ObservationIgnored private var caffeinate: Process?
    /// Called with true while the macOS password dialog is up.
    @ObservationIgnored var onPasswordPrompt: (Bool) -> Void = { _ in }
    @ObservationIgnored private var lastReading = Date.distantPast
    @ObservationIgnored private var lastAlert: (isHeat: Bool, at: Date)?
    @ObservationIgnored private var wasAtRisk = false
    @ObservationIgnored private let sensors = TemperatureSensors()
    @ObservationIgnored private var lastNotes = Date.distantPast

    var isAwake: Bool { isSoftAwake || isSleepDisabled }
    var risk: PowerRisk? { PowerGuard.risk(isAwake: isAwake, thermal: thermal, battery: battery, batteryTemperature: batteryTemperature) }

    // MARK: Polling

    func tick(now: Date, isVisible: Bool, showingGuard: Bool, settings: AppSettings) {
        if let end = softAwakeEndsAt, end <= now { stopSoftAwake() }
        if now.timeIntervalSince(lastReading) >= (isVisible ? 3 : 15) {
            lastReading = now
            readSensors()
        }
        var metrics: [DisplayMetric] = []
        if settings.placement.showsNotch { metrics += [settings.notchMetric, settings.notchDetail] }
        if settings.placement.showsMenuBarIcon { metrics.append(settings.menuMetric) }
        if isVisible || settings.healthWidget || metrics.contains(where: { [.cpu, .ram, .down, .up].contains($0) }) {
            if now.timeIntervalSince(lastMetrics) >= 2 { readMetrics(now: now) }
        }
        if now.timeIntervalSince(lastDisk) >= 60 {
            lastDisk = now
            Task { disk = await Task.detached(priority: .utility) { SystemReadings.disk() }.value }
        }
        if showingGuard && !settings.presenting && now.timeIntervalSince(lastNotes) >= 5 { readProcesses(now: now) }
        let top = processes.filter { $0.name != "QuotaBar" }.max { $0.cpu < $1.cpu }
        let found = MacHealth.notes(
            thermal: thermal, busiest: top.map { BusyApp(name: $0.name, cpu: $0.cpu) },
            isMemoryCritical: (pressure ?? 0) >= 4, freeDiskBytes: disk?.free,
            warningBytes: Int64(settings.diskWarningGB) * 1_000_000_000)
        if found != notes { notes = found }
        refreshSleepDisabled()
    }

    func refreshAll() {
        readSensors()
        refreshSleepDisabled()
    }

    private func readSensors() {
        let level: ThermalLevel = switch ProcessInfo.processInfo.thermalState {
        case .nominal: .nominal
        case .fair: .fair
        case .serious: .serious
        case .critical: .critical
        @unknown default: .nominal
        }
        if level != thermal { thermal = level }
        let power = Self.readBattery()
        if power != battery { battery = power }
        var averages = [0.0, 0, 0]
        if getloadavg(&averages, 3) > 0 { load = averages[0] }
        let temperatures = sensors.read()
        chipTemperature = MacHealth.chipTemperature(temperatures.chip)
        batteryTemperature = MacHealth.batteryTemperature(temperatures.battery)
    }

    private func readMetrics(now: Date) {
        if now.timeIntervalSince(lastMetrics) > 30 { previousCPU = nil }
        lastMetrics = now
        let ticks = SystemReadings.cpu()
        cpu = ticks?.fraction(since: previousCPU)
        previousCPU = ticks
        ram = SystemReadings.ram()
        var level: Int32 = 0, size = MemoryLayout<Int32>.size
        pressure = sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 ? level : nil
        let sample = SystemReadings.network()
        traffic = sample?.rate(since: previousNetwork)
        previousNetwork = sample
        if battery != nil { health = BatteryDetails.read() }
    }

    private func readProcesses(now: Date) {
        guard !readingProcesses else { return }
        lastNotes = now
        readingProcesses = true
        Task {
            defer { readingProcesses = false }
            let result = await Command.run("/bin/ps", ["-Aeo", "pcpu=,rss=,comm="], timeout: 4)
            processes = await Task.detached(priority: .utility) { ProcessUsage.parse(result.output) }.value
        }
    }

    private static func readBattery() -> Battery? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let info = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  info[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = info[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = info[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
            return Battery(
                percent: Int((Double(current) / Double(maximum) * 100).rounded()),
                isPluggedIn: info[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
                isCharging: info[kIOPSIsChargingKey] as? Bool ?? false)
        }
        return nil
    }

    /// The live kernel value, readable without privileges. This is what `pmset -g` prints.
    private static func readSleepDisabled() -> Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return false }
        defer { IOObjectRelease(root) }
        let value = IORegistryEntryCreateCFProperty(root, "SleepDisabled" as CFString, kCFAllocatorDefault, 0)
        return value?.takeRetainedValue() as? Bool ?? false
    }

    private func refreshSleepDisabled() {
        let value = Self.readSleepDisabled()
        if value != isSleepDisabled { isSleepDisabled = value }
    }

    /// Returns a risk once when it begins, not on every tick.
    func newRisk() -> PowerRisk? {
        let current = risk
        defer { wasAtRisk = current != nil }
        guard let current else { return nil }
        let isHeat = if case .lowBattery = current { false } else { true }
        if let lastAlert, lastAlert.isHeat == isHeat {
            // A reading hovering around its limit must not alert again and again.
            if wasAtRisk || Date().timeIntervalSince(lastAlert.at) < 15 * 60 { return nil }
        }
        lastAlert = (isHeat, Date())
        return current
    }

    // MARK: Soft Awake

    func startSoftAwake(_ preset: Preset, nextReset: Date?) {
        let end: Date?
        switch preset {
        case .oneHour: end = Date() + 3600
        case .threeHours: end = Date() + 3 * 3600
        case .untilReset:
            guard let nextReset else { return }
            end = nextReset
        case .indefinite: end = nil
        }
        stopSoftAwake()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
        // -w ties it to this app, so it also ends if QuotaBar crashes or is force quit.
        process.arguments = ["-dims", "-w", "\(ProcessInfo.processInfo.processIdentifier)"]
        if let end {
            process.arguments! += ["-t", "\(max(1, Int(end.timeIntervalSinceNow)))"]
        }
        process.terminationHandler = { [weak self] ended in
            Task { @MainActor in
                guard let self, self.caffeinate === ended else { return }
                self.clearSoftAwake()
            }
        }
        do { try process.run() } catch { return }
        caffeinate = process
        isSoftAwake = true
        softAwakeEndsAt = end
        activePreset = preset
        lastPreset = preset
        safeguardNote = nil
    }

    func stopSoftAwake() {
        let process = caffeinate
        clearSoftAwake()
        process?.terminate()
    }

    func stopForSafety(_ risk: PowerRisk) {
        guard isSoftAwake else { return }
        stopSoftAwake()
        switch risk {
        case .heat, .hotBattery: safeguardNote = "Soft Awake was turned off because the Mac got hot."
        case .lowBattery: safeguardNote = "Soft Awake was turned off because the battery is low."
        }
    }

    func dismissNote() { safeguardNote = nil }

    private func clearSoftAwake() {
        caffeinate = nil
        isSoftAwake = false
        softAwakeEndsAt = nil
        activePreset = nil
    }

    // MARK: Lid-Closed Mode

    /// Same effect as the `awake` / `normal` shell aliases, through the macOS password dialog.
    @discardableResult
    func setSleepDisabled(_ disabled: Bool) async -> Bool {
        guard !isChangingLidMode else { return false }
        lidModeError = nil
        // The setting can change outside the app. Never ask for a password to set what is already set.
        refreshSleepDisabled()
        guard isSleepDisabled != disabled else { return true }

        isChangingLidMode = true
        onPasswordPrompt(true)
        defer {
            isChangingLidMode = false
            onPasswordPrompt(false)
        }
        let script = "do shell script \"/usr/bin/pmset -a disablesleep \(disabled ? 1 : 0)\" with administrator privileges"
        let result = await Command.run("/usr/bin/osascript", ["-e", script])
        // The system may apply the change a moment after the command returns.
        if result.status == 0 {
            for _ in 0..<30 where Self.readSleepDisabled() != disabled {
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        refreshSleepDisabled()
        let cancelled = result.error.contains("-128")
        if isSleepDisabled != disabled, !cancelled {
            lidModeError = disabled
                ? "Could not turn this on. Try again."
                : "Still on. Try again, or run in Terminal: sudo pmset -a disablesleep 0"
        }
        return isSleepDisabled == disabled
    }

    func setPreview(thermal: ThermalLevel, battery: Battery, load: Double, sleepDisabled: Bool, softAwakeEndsAt: Date?,
                    chip: Double, batteryHeat: Double, notes: [String]) {
        chipTemperature = chip
        batteryTemperature = batteryHeat
        cpu = sleepDisabled ? 0.91 : 0.23
        ram = Capacity(total: 16 << 30, used: sleepDisabled ? 15 << 30 : 9 << 30)
        disk = Capacity(total: 512_000_000_000, used: sleepDisabled ? 506_000_000_000 : 312_000_000_000)
        pressure = sleepDisabled ? 4 : 1
        traffic = Traffic(down: 2_600_000, up: 340_000)
        health = BatteryDetails(cycles: 208, maximum: 94, remaining: 9600)
        self.notes = notes
        self.thermal = thermal
        self.battery = battery
        self.load = load
        isSleepDisabled = sleepDisabled
        self.softAwakeEndsAt = softAwakeEndsAt
        isSoftAwake = softAwakeEndsAt != nil
        activePreset = isSoftAwake ? .threeHours : nil
    }
}
