import Foundation

public struct Capacity: Equatable, Sendable {
    public let total: Int64
    public let used: Int64
    public var free: Int64 { total - used }
    public var fraction: Double { Double(used) / Double(total) }

    public init?(total: Int64, used: Int64) {
        guard total > 0, used >= 0 else { return nil }
        self.total = total
        self.used = min(total, used)
    }
}

public struct ProcessUsage: Equatable, Sendable {
    public let name: String
    public var cpu: Double
    public var bytes: Int64

    /// Group helper processes by the outer application. Keep standalone CLI tools too.
    public static func parse(_ output: String) -> [ProcessUsage] {
        var totals = [String: ProcessUsage]()
        for line in output.split(separator: "\n") {
            let fields = line.split(maxSplits: 2, whereSeparator: \.isWhitespace)
            guard fields.count == 3, let cpu = Double(fields[0].replacingOccurrences(of: ",", with: ".")),
                  cpu.isFinite, let kb = Int64(fields[1]), kb >= 0 else { continue }
            let path = fields[2].split(separator: "/")
            guard let name = path.first(where: { $0.hasSuffix(".app") }).map({ String($0.dropLast(4)) })
                    ?? path.last.map(String.init), !name.isEmpty else { continue }
            totals[name, default: ProcessUsage(name: name, cpu: 0, bytes: 0)].cpu += cpu
            totals[name]?.bytes += kb * 1024
        }
        return totals.values.sorted { $0.name < $1.name }
    }
}

public struct CPUTicks: Sendable {
    public let busy, idle: UInt64

    public init(busy: UInt64, idle: UInt64) {
        self.busy = busy
        self.idle = idle
    }

    public func fraction(since previous: Self?) -> Double? {
        guard let previous, busy >= previous.busy, idle >= previous.idle else { return nil }
        let delta = Double(busy - previous.busy)
        let total = delta + Double(idle - previous.idle)
        return total > 0 ? delta / total : nil
    }
}

public struct Traffic: Sendable {
    public var down: Double
    public var up: Double
    public init(down: Double, up: Double) {
        self.down = down
        self.up = up
    }
}

public struct NetworkSample: Sendable {
    public var interfaces: [String: (down: UInt64, up: UInt64)] = [:]
    public var time: TimeInterval

    public init(time: TimeInterval) { self.time = time }

    public func rate(since previous: Self?) -> Traffic? {
        guard let previous, time > previous.time, time - previous.time <= 30 else { return nil }
        let elapsed = time - previous.time
        var sum = Traffic(down: 0, up: 0)
        for (name, current) in interfaces {
            guard let old = previous.interfaces[name], current.down >= old.down, current.up >= old.up else { continue }
            sum.down += Double(current.down - old.down) / elapsed
            sum.up += Double(current.up - old.up) / elapsed
        }
        return sum
    }
}
