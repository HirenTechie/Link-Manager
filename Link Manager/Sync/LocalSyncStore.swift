import CoreData
import Foundation

/// Reads this iPhone's links and categories for sync, and writes changes from the account back.
@MainActor
final class LocalSyncStore {
    let context: NSManagedObjectContext
    let thumbnailsDirectory: URL?

    init(context: NSManagedObjectContext, thumbnails: URL? = nil) {
        self.context = context
        self.thumbnailsDirectory = thumbnails
    }

    func snapshot() -> SyncSnapshot {
        let categories = fetchCategories()
        var links: [SyncLink] = []
        var assignedIDs = false
        for content in (try? context.fetch(Content.fetchRequest())) ?? [] {
            guard let url = content.savedLinkUrl, !url.isEmpty else { continue }
            if content.id == nil {
                content.id = UUID()
                assignedIDs = true
            }
            links.append(SyncLink(
                id: content.id!, url: url, title: content.title,
                categoryKey: content.category.map(Self.key(for:)),
                isFavorite: content.isFavorite,
                savedAt: content.creationDate ?? Date(timeIntervalSince1970: 0),
                note: content.subtitle))
        }
        if assignedIDs { try? context.save() }
        return SyncSnapshot(
            links: links.sorted { $0.id.uuidString < $1.id.uuidString },
            categories: categories.map { category in
                SyncCategory(key: Self.key(for: category), name: category.name ?? "",
                             symbolName: category.symbolName, colorName: category.colorName,
                             sortOrder: Int(category.sortOrder), builtInKey: category.builtInKey)
            })
    }

    /// Adds or updates links and categories. A link with a new ID but an address already on this
    /// iPhone takes the account's ID instead of becoming a duplicate.
    func apply(links: [SyncLink], categories: [SyncCategory]) throws {
        var categoriesByKey = Dictionary(fetchCategories().map { (Self.key(for: $0), $0) }, uniquingKeysWith: { first, _ in first })
        for incoming in categories {
            let category = categoriesByKey[incoming.key] ?? {
                let made = Category(context: context)
                made.id = UUID()
                made.createdAt = Date()
                categoriesByKey[incoming.key] = made
                return made
            }()
            category.name = incoming.name
            category.symbolName = incoming.symbolName
            category.colorName = incoming.colorName
            category.sortOrder = Int32(incoming.sortOrder)
            category.builtInKey = incoming.builtInKey
        }

        let existing = (try? context.fetch(Content.fetchRequest())) ?? []
        let byID = Dictionary(existing.compactMap { content in content.id.map { ($0, content) } }, uniquingKeysWith: { first, _ in first })
        let byAddress = Dictionary(existing.compactMap { content in content.savedLinkUrl.map { (URLKey.make($0), content) } },
                                   uniquingKeysWith: { first, _ in first })
        for incoming in links {
            let content = byID[incoming.id] ?? byAddress[URLKey.make(incoming.url)] ?? Content(context: context)
            content.id = incoming.id
            content.savedLinkUrl = incoming.url
            if content.domainName == nil {
                content.domainName = URL(string: incoming.url).flatMap(MetadataService.displayDomain(for:))
            }
            content.title = incoming.title
            content.subtitle = incoming.note
            content.creationDate = incoming.savedAt
            content.favoritedAt = incoming.isFavorite ? (content.favoritedAt ?? Date()) : nil
            content.isFavorite = incoming.isFavorite
            content.category = incoming.categoryKey.flatMap { categoriesByKey[$0] }
        }
        if context.hasChanges { try context.save() }
    }

    /// Deleting a category keeps its links, in Unsorted.
    func delete(linkIDs: Set<UUID>, categoryKeys: Set<String>) throws {
        if !linkIDs.isEmpty {
            for content in (try? context.fetch(Content.fetchRequest())) ?? [] where content.id.map(linkIDs.contains) == true {
                context.delete(content)
            }
        }
        if !categoryKeys.isEmpty {
            for category in fetchCategories() where categoryKeys.contains(Self.key(for: category)) {
                for link in (category.contents?.allObjects as? [Content]) ?? [] { link.category = nil }
                context.delete(category)
            }
        }
        if context.hasChanges { try context.save() }
    }

    /// Signing out with "Remove from this iPhone": no links, and the starting categories back.
    func removeAll() throws {
        for content in (try? context.fetch(Content.fetchRequest())) ?? [] {
            if let file = ThumbnailStore.fileURL(forStored: content.thumbIconUrl, in: thumbnailsDirectory ?? ThumbnailStore.directory) {
                try? FileManager.default.removeItem(at: file)
            }
            context.delete(content)
        }
        for group in (try? context.fetch(LinkGroup.fetchRequest())) ?? [] { context.delete(group) }
        for category in fetchCategories() { context.delete(category) }
        let categories = CategoryStore(context: context)
        for item in BuiltInCategory.seededOnFirstLaunch {
            categories.makeCategory(name: item.name, symbol: item.symbol, color: item.color, builtInKey: item.key)
        }
        try context.save()
    }

    private func fetchCategories() -> [Category] {
        let request = Category.fetchRequest()
        request.sortDescriptors = [NSSortDescriptor(keyPath: \Category.sortOrder, ascending: true)]
        return (try? context.fetch(request)) ?? []
    }

    static func key(for category: Category) -> String {
        SyncCategory.key(builtInKey: category.builtInKey, name: category.name ?? "")
    }
}
