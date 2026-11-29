import Foundation

/// Home groups links by the day they were saved.
nonisolated enum LinkDay: Int, CaseIterable, Comparable, Sendable {
    case today, yesterday, thisWeek, earlier

    var title: String {
        switch self {
        case .today: "Today"
        case .yesterday: "Yesterday"
        case .thisWeek: "This week"
        case .earlier: "Earlier"
        }
    }

    /// "This week" means the 7 days ending today, so it never overlaps Today or Yesterday.
    static func day(for date: Date?, now: Date = Date(), calendar: Calendar = .current) -> LinkDay {
        guard let date else { return .earlier }
        if calendar.isDate(date, inSameDayAs: now) { return .today }
        let startOfToday = calendar.startOfDay(for: now)
        if let startOfYesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday),
           date >= startOfYesterday, date < startOfToday { return .yesterday }
        if let weekStart = calendar.date(byAdding: .day, value: -6, to: startOfToday),
           date >= weekStart, date < startOfToday { return .thisWeek }
        return .earlier
    }

    /// Groups `items` (already sorted) into one section per calendar day: "Today", "Yesterday",
    /// the weekday this week ("Thu"), then the date ("27 May", or "27 May 2025" in another year). Sections follow the order of
    /// `items`, so oldest-first sorting puts the oldest day first. Links with no date go last.
    static func sections<Item>(
        _ items: [Item], date: (Item) -> Date?, now: Date = Date(), calendar: Calendar = .current,
        locale: Locale = .current
    ) -> [LinkDaySection<Item>] {
        var order: [Date] = []
        var buckets: [Date: [Item]] = [:]
        var undated: [Item] = []
        for item in items {
            guard let when = date(item) else { undated.append(item); continue }
            let day = calendar.startOfDay(for: when)
            if buckets[day] == nil { order.append(day) }
            buckets[day, default: []].append(item)
        }
        var result = order.map { day in
            LinkDaySection(id: "\(day.timeIntervalSince1970)",
                           title: title(for: day, now: now, calendar: calendar, locale: locale),
                           items: buckets[day] ?? [])
        }
        if !undated.isEmpty { result.append(LinkDaySection(id: "undated", title: "Earlier", items: undated)) }
        return result
    }

    /// "Today", "Yesterday", the weekday within the last week ("Thu"), then "27 May", or
    /// "27 May 2025" when it isn't this year. Same words as the time on the rows.
    static func title(for day: Date, now: Date, calendar: Calendar, locale: Locale) -> String {
        let base = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar,
                                    timeZone: calendar.timeZone)
        switch self.day(for: day, now: now, calendar: calendar) {
        case .today: return LinkDay.today.title
        case .yesterday: return LinkDay.yesterday.title
        case .thisWeek: return day.formatted(base.weekday(.abbreviated))
        case .earlier: break
        }
        var style = base.day().month(.abbreviated)
        if !calendar.isDate(day, equalTo: now, toGranularity: .year) { style = style.year() }
        return day.formatted(style)
    }

    static func < (lhs: LinkDay, rhs: LinkDay) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// One day's links on Home (canvas: day sections).
nonisolated struct LinkDaySection<Item> {
    let id: String
    let title: String
    let items: [Item]
}

extension LinkDaySection: Sendable where Item: Sendable {}
