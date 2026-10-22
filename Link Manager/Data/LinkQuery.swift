import Foundation

/// "Sort by" in the Home and Favorites menus (Menus board).
enum LinkSortField: String, CaseIterable, Identifiable {
    case date, title, website

    var id: String { rawValue }

    var name: String {
        switch self {
        case .date: "Date saved"
        case .title: "Title"
        case .website: "Website"
        }
    }

    /// The two order choices read differently per field: "Newest first" vs "A to Z".
    func orderName(ascending: Bool) -> String {
        switch self {
        case .date: ascending ? "Oldest first" : "Newest first"
        case .title, .website: ascending ? "A to Z" : "Z to A"
        }
    }

    /// Date sorts default to newest first; text sorts default to A to Z.
    var defaultAscending: Bool { self != .date }
}

/// Search and sort for the links lists. Works on the already-fetched array.
enum LinkQuery {
    static func matches(_ link: Content, search: String) -> Bool {
        let terms = search.split(whereSeparator: \.isWhitespace).map(String.init)
        if terms.isEmpty { return true }
        let haystack = [link.title, link.savedLinkUrl, link.subtitle, link.domainName, link.category?.name]
            .compactMap { $0 }.joined(separator: " ")
        return terms.allSatisfy { haystack.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    /// Filters by `search`, then sorts. Ties keep the incoming (newest first) order.
    static func apply(_ links: [Content], search: String, field: LinkSortField, ascending: Bool) -> [Content] {
        let filtered = links.filter { matches($0, search: search) }
        guard field != .date else {
            // Incoming order is newest first.
            return ascending ? filtered.reversed() : filtered
        }
        let keyed = filtered.enumerated().map { (index: $0.offset, link: $0.element) }
        let sorted = keyed.sorted { lhs, rhs in
            let order = compare(lhs.link, rhs.link, field: field)
            if order == .orderedSame { return lhs.index < rhs.index }
            return ascending ? order == .orderedAscending : order == .orderedDescending
        }
        return sorted.map(\.link)
    }

    private static func compare(_ a: Content, _ b: Content, field: LinkSortField) -> ComparisonResult {
        switch field {
        case .title, .date:
            return a.displayTitle.localizedStandardCompare(b.displayTitle)
        case .website:
            let byDomain = a.displayDomain.localizedStandardCompare(b.displayDomain)
            return byDomain == .orderedSame ? a.displayTitle.localizedStandardCompare(b.displayTitle) : byDomain
        }
    }
}
