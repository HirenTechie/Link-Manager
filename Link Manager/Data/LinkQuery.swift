import CoreData
import Foundation

/// "Sort by" in the Home and Favorites menus (Menus board).
enum LinkSortField: String, CaseIterable, Identifiable {
    case date, category, title, website

    var id: String { rawValue }

    var name: String {
        switch self {
        case .date: "Date saved"
        case .category: "Category"
        case .title: "Title"
        case .website: "Website"
        }
    }

    /// The two order choices read differently per field: "Newest first" vs "A to Z".
    func orderName(ascending: Bool) -> String {
        switch self {
        case .date, .category: ascending ? "Oldest first" : "Newest first"
        case .title, .website: ascending ? "A to Z" : "Z to A"
        }
    }

    /// Date sorts default to newest first; text sorts default to A to Z.
    var defaultAscending: Bool { self != .date && self != .category }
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
        guard field != .date, field != .category else {
            // Incoming order is newest first. Category sorts by date inside each section.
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
        case .title, .date, .category:
            return a.displayTitle.localizedStandardCompare(b.displayTitle)
        case .website:
            let byDomain = a.displayDomain.localizedStandardCompare(b.displayDomain)
            return byDomain == .orderedSame ? a.displayTitle.localizedStandardCompare(b.displayTitle) : byDomain
        }
    }
}

/// Home and Favorites sorted by category: one section per category, in the order you keep
/// on the Categories tab, with Unsorted last. Links keep the order they come in.
@MainActor
enum LinkCategorySections {
    struct Section: Identifiable {
        /// The category's ID, or nil for Unsorted.
        let category: Category?
        let items: [Content]

        var id: NSManagedObjectID? { category?.objectID }
        var title: String { category?.displayName ?? "Unsorted" }
    }

    static func sections(_ links: [Content]) -> [Section] {
        var byCategory: [NSManagedObjectID: [Content]] = [:]
        var categories: [NSManagedObjectID: Category] = [:]
        var unsorted: [Content] = []
        for link in links {
            if let category = link.category {
                byCategory[category.objectID, default: []].append(link)
                categories[category.objectID] = category
            } else {
                unsorted.append(link)
            }
        }
        let ordered = categories.values.sorted {
            ($0.sortOrder, $0.createdAt ?? .distantPast) < ($1.sortOrder, $1.createdAt ?? .distantPast)
        }
        var sections = ordered.map { Section(category: $0, items: byCategory[$0.objectID] ?? []) }
        if !unsorted.isEmpty { sections.append(Section(category: nil, items: unsorted)) }
        return sections
    }
}
