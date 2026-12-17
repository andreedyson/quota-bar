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
    private(set) var memoryDetail = ""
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
    @ObservationIgnored private var busiest: BusyApp?
    @ObservationIgnored private var lastNotes = Date.distantPast

    var isAwake: Bool { isSoftAwake || isSleepDisabled }
    var risk: PowerRisk? { PowerGuard.risk(isAwake: isAwake, thermal: thermal, battery: battery, batteryTemperature: batteryTemperature) }

    // MARK: Polling

    func tick(now: Date, isVisible: Bool) {
        if let end = softAwakeEndsAt, end <= now { stopSoftAwake() }
        if now.timeIntervalSince(lastReading) >= (isVisible ? 3 : 15) {
            lastReading = now
            readSensors()
        }
        if isVisible, now.timeIntervalSince(lastNotes) >= 10 { readNotes(now: now) }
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

    /// Only runs while the popover is open, and only looks for a busy app when the Mac is warm.
    private func readNotes(now: Date) {
        lastNotes = now
        Task {
            if thermal >= .fair {
                let result = await Command.run("/bin/ps", ["-Aeo", "pcpu=,comm="])
                busiest = BusyApp.busiest(inPsOutput: result.output, excluding: "QuotaBar")
            }
            var level: Int32 = 1, size = MemoryLayout<Int32>.size
            sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0)
            memoryDetail = level >= 4 ? "Memory pressure: critical" : level >= 2 ? "Memory pressure: high" : "Memory pressure: normal"
            let disk = try? URL(fileURLWithPath: NSHomeDirectory())
                .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            let found = MacHealth.notes(
                thermal: thermal, busiest: busiest, isMemoryCritical: level >= 4,
                freeDiskBytes: disk?.volumeAvailableCapacityForImportantUsage)
            if found != notes { notes = found }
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
