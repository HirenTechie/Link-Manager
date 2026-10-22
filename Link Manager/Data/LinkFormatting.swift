import Foundation

/// Text for dates on link rows and the link detail screen.
nonisolated enum LinkFormatting {
    /// Right side of a row: "now", "12m", "2h", "1d", "Mon", "12 Oct".
    static func listTime(for date: Date?, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let date else { return "" }
        switch LinkDay.day(for: date, now: now, calendar: calendar) {
        case .today:
            let seconds = max(0, now.timeIntervalSince(date))
            if seconds < 60 { return "now" }
            if seconds < 3600 { return "\(Int(seconds / 60))m" }
            return "\(Int(seconds / 3600))h"
        case .yesterday:
            return "1d"
        case .thisWeek:
            return format(date, template: "EEE", calendar: calendar)
        case .earlier:
            let sameYear = calendar.isDate(date, equalTo: now, toGranularity: .year)
            return format(date, template: sameYear ? "d MMM" : "d MMM y", calendar: calendar)
        }
    }

    /// Under a link's title: "Saved today, 9:12 AM", "Saved yesterday, 9:12 AM", "Saved 12 Oct 2026".
    static func savedAt(for date: Date?, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let date else { return "" }
        let time = format(date, template: "jmm", calendar: calendar)
        switch LinkDay.day(for: date, now: now, calendar: calendar) {
        case .today: return "Saved today, \(time)"
        case .yesterday: return "Saved yesterday, \(time)"
        case .thisWeek, .earlier: return "Saved \(format(date, template: "d MMM y", calendar: calendar))"
        }
    }

    private static func format(_ date: Date, template: String, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = calendar.locale ?? .current
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date)
    }
}
