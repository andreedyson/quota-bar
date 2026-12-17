import Foundation

public enum ThermalLevel: Int, Comparable, Sendable {
    case nominal, fair, serious, critical

    public var label: String {
        switch self {
        case .nominal: "Nominal"
        case .fair: "Fair"
        case .serious: "Serious"
        case .critical: "Critical"
        }
    }

    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

public struct Battery: Equatable, Sendable {
    public var percent: Int
    public var isPluggedIn: Bool
    public var isCharging: Bool

    public init(percent: Int, isPluggedIn: Bool, isCharging: Bool) {
        self.percent = percent
        self.isPluggedIn = isPluggedIn
        self.isCharging = isCharging
    }
}

public enum PowerRisk: Equatable, Sendable {
    case heat(ThermalLevel)
    case lowBattery(Int)
}

public enum PowerGuard {
    /// Only a Mac that is being kept awake can be at risk.
    public static func risk(isAwake: Bool, thermal: ThermalLevel, battery: Battery?) -> PowerRisk? {
        guard isAwake else { return nil }
        if thermal >= .serious { return .heat(thermal) }
        if let battery, !battery.isPluggedIn, battery.percent < 20 { return .lowBattery(battery.percent) }
        return nil
    }

    /// Reads `SleepDisabled` from `pmset -g`. Nil when the line is missing.
    public static func sleepDisabled(inPmsetOutput output: String) -> Bool? {
        for line in output.split(separator: "\n") {
            let parts = line.split(whereSeparator: \.isWhitespace)
            if parts.count >= 2, parts[0] == "SleepDisabled" { return parts[1] == "1" }
        }
        return nil
    }
}
