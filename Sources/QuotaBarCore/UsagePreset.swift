import Foundation

/// Manual imports use the longer-limit slot for a single billing cycle or daily allowance.
public enum UsagePreset: String, Codable, CaseIterable, Sendable {
    case cursor = "Cursor"
    case copilot = "GitHub Copilot"
    case gemini = "Gemini CLI"

    public var period: String { self == .gemini ? "Day" : "Month" }

    public var hint: String {
        switch self {
        case .cursor: "Paste included usage, e.g. $8.50 / $20 used"
        case .copilot: "Paste credits, e.g. 120 of 300 used"
        case .gemini: "Paste one model’s quota from /stats model, e.g. 72% left"
        }
    }

    public func parse(_ text: String, now: Date) -> ParsedUsage {
        var result = ParsedUsage()
        let input = text.lowercased().replacingOccurrences(of: ",", with: "")
        let parsed = UsageParser.parse(input, fallback: .weekly, now: now)
        var value = parsed.weekly ?? parsed.session ?? .init()
        // Ignore slash-separated dates in a billing range.
        let amounts = input.replacing(#/\b\d{1,4}\/\d{1,2}\/\d{1,4}\b/#, with: "")
        if let match = amounts.firstMatch(of: #/(\d+(?:\.\d+)?)\s*(?:credits?|requests?)?\s*(?:\/|of)\s*\$?(\d+(?:\.\d+)?)(?![\d\/])/#),
           let amount = Double(match.1), let limit = Double(match.2), limit > 0 {
            let fraction = min(100, 100 * amount / limit)
            value.remaining = input.contains("left") || input.contains("remaining") ? fraction : 100 - fraction
        }
        if value.remaining != nil || value.resetsAt != nil { result.weekly = value }
        return result
    }
}

extension Provider {
    public func label(_ kind: WindowKind) -> String { kind == .session ? "5-hour" : preset?.period ?? "Week" }

    public func nextPlanReset(after date: Date, calendar: Calendar = .current) -> Date {
        switch preset {
        case .cursor, .copilot: calendar.date(byAdding: .month, value: 1, to: date) ?? date + 30 * 86400
        case .gemini: calendar.date(byAdding: .day, value: 1, to: date) ?? date + 86400
        case nil: date + WindowKind.weekly.duration
        }
    }
}
