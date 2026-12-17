import Foundation
@testable import QuotaBarCore

let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Jakarta")!
    return c
}()

func date(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
}

/// Thursday.
let now = date(2026, 12, 17, 11, 0)
let hour: TimeInterval = 3600
let day: TimeInterval = 86400

func provider(
    _ name: String, session: (Double, TimeInterval?)? = nil, weekly: (Double, TimeInterval?)? = nil,
    tickets: [TimeInterval?] = []
) -> Provider {
    Provider(
        name: name, accent: .graphite,
        session: session.map { QuotaWindow(remaining: $0.0, resetsAt: $0.1.map { now + $0 }) },
        weekly: weekly.map { QuotaWindow(remaining: $0.0, resetsAt: $0.1.map { now + $0 }) },
        tickets: tickets.map { ResetTicket(expiresAt: $0.map { now + $0 }) }, updatedAt: now)
}
