import Foundation

/// A link as the sync engine sees it, independent of Core Data and Firebase.
nonisolated struct SyncLink: Equatable, Sendable {
    var id: UUID
    var url: String
    var title: String?
    /// `SyncCategory.key` of its category; nil means Unsorted.
    var categoryKey: String?
    var isFavorite: Bool
    var savedAt: Date
    /// The person's own note (`Content.subtitle`).
    var note: String? = nil
}

nonisolated struct SyncCategory: Equatable, Sendable {
    var key: String
    var name: String
    var symbolName: String? = nil
    var colorName: String? = nil
    var sortOrder: Int = 0
    var builtInKey: String? = nil

    /// Built-ins match by their key even after a rename; other categories match by name.
    static func key(builtInKey: String?, name: String) -> String {
        if let builtInKey { return "builtin:\(builtInKey)" }
        return "name:" + name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

/// Combines this iPhone's links with the account's when someone signs in.
nonisolated enum SyncMerger {
    struct Result: Equatable, Sendable {
        var links: [SyncLink]
        var categories: [SyncCategory]
    }

    /// Same web address = one link. It keeps the account's ID, the older date, and is a
    /// favorite if either copy was. A link whose category no longer exists goes to Unsorted.
    static func merge(local: [SyncLink], remote: [SyncLink],
                      localCategories: [SyncCategory] = [], remoteCategories: [SyncCategory] = []) -> Result {
        var categories: [String: SyncCategory] = [:]
        for category in localCategories + remoteCategories where categories[category.key] == nil {
            categories[category.key] = category
        }

        var byURL: [String: SyncLink] = [:]
        // Remote first, so the account's copy is the base and its ID survives.
        for link in remote + local {
            let key = URLKey.make(link.url)
            guard var existing = byURL[key] else {
                byURL[key] = link
                continue
            }
            existing.savedAt = min(existing.savedAt, link.savedAt)
            existing.isFavorite = existing.isFavorite || link.isFavorite
            existing.title = existing.title ?? link.title
            existing.note = existing.note ?? link.note
            existing.categoryKey = existing.categoryKey ?? link.categoryKey
            byURL[key] = existing
        }

        let links = byURL.values.map { link -> SyncLink in
            var link = link
            if let key = link.categoryKey, categories[key] == nil { link.categoryKey = nil }
            return link
        }
        .sorted { ($0.savedAt, $0.url) > ($1.savedAt, $1.url) }

        return Result(links: links, categories: categories.values.sorted { $0.key < $1.key })
    }
}

/// Compares web addresses the way people do: case-insensitive host, no trailing slash, no #fragment.
nonisolated enum URLKey {
    static func make(_ string: String) -> String {
        guard var parts = URLComponents(string: string.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return string
        }
        parts.scheme = parts.scheme?.lowercased()
        parts.host = parts.host?.lowercased()
        parts.fragment = nil
        while parts.path.count > 1, parts.path.hasSuffix("/") { parts.path.removeLast() }
        if parts.path == "/" { parts.path = "" }
        return parts.string ?? string
    }
}
