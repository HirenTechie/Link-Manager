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

    /// Groups `items` (already sorted) into sections, keeping their order inside each section
    /// and leaving out empty sections.
    static func sections<Item>(
        _ items: [Item], date: (Item) -> Date?, now: Date = Date(), calendar: Calendar = .current
    ) -> [(day: LinkDay, items: [Item])] {
        var buckets: [LinkDay: [Item]] = [:]
        for item in items {
            buckets[day(for: date(item), now: now, calendar: calendar), default: []].append(item)
        }
        return LinkDay.allCases.compactMap { day in
            buckets[day].map { (day, $0) }
        }
    }

    static func < (lhs: LinkDay, rhs: LinkDay) -> Bool { lhs.rawValue < rhs.rawValue }
}
