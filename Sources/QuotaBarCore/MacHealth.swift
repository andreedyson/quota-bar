import Foundation

public struct BusyApp: Equatable, Sendable {
    public var name: String
    /// Percent of one CPU core, as in Activity Monitor.
    public var cpu: Double

    public init(name: String, cpu: Double) {
        self.name = name
        self.cpu = cpu
    }

    /// Reads `ps -Aeo pcpu=,comm=` and adds up helpers under the app they belong to.
    public static func busiest(inPsOutput output: String, excluding own: String) -> BusyApp? {
        var totals: [String: Double] = [:]
        for line in output.split(separator: "\n") {
            let parts = line.trimmingCharacters(in: .whitespaces).split(separator: " ", maxSplits: 1)
            guard parts.count == 2, let cpu = Double(parts[0].replacingOccurrences(of: ",", with: ".")) else { continue }
            // Only apps: those are what a person can quit.
            guard let app = parts[1].split(separator: "/").first(where: { $0.hasSuffix(".app") }) else { continue }
            totals[String(app.dropLast(4)), default: 0] += cpu
        }
        totals[own] = nil
        return totals.max { $0.value < $1.value }.map { BusyApp(name: $0.key, cpu: $0.value) }
    }
}

public enum MacHealth {
    public static let lowDiskBytes: Int64 = 10_000_000_000

    /// Highest believable reading. Some sensors report placeholders such as -22.
    public static func chipTemperature(_ readings: [Double]) -> Double? {
        readings.filter { (1...130).contains($0) }.max()
    }

    public static func batteryTemperature(_ readings: [Double]) -> Double? {
        let valid = readings.filter { (1...100).contains($0) }
        return valid.isEmpty ? nil : valid.reduce(0, +) / Double(valid.count)
    }

    /// Short notes that are only worth space when something is off.
    public static func notes(
        thermal: ThermalLevel, busiest: BusyApp?, isMemoryCritical: Bool, freeDiskBytes: Int64?, warningBytes: Int64 = lowDiskBytes
    ) -> [String] {
        var notes: [String] = []
        if thermal >= .fair, let busiest, busiest.cpu >= 20 {
            notes.append("\(busiest.name) is using \(Int(busiest.cpu.rounded()))% CPU")
        }
        if isMemoryCritical { notes.append("Memory is full") }
        if let freeDiskBytes, freeDiskBytes < warningBytes {
            notes.append("\(max(0, freeDiskBytes) / 1_000_000_000)\u{00A0}GB\u{00A0}disk\u{00A0}left")
        }
        return notes
    }
}
