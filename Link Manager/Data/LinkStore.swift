import CoreData
import Foundation

/// Changes to saved links from the app: favorite, move, edit and delete, singly or in bulk.
@MainActor
final class LinkStore {
    let context: NSManagedObjectContext

    init(context: NSManagedObjectContext) {
        self.context = context
    }

    func setFavorite(_ links: [Content], to isFavorite: Bool, now: Date = Date()) throws {
        for link in links where link.isFavorite != isFavorite {
            link.isFavorite = isFavorite
            link.favoritedAt = isFavorite ? now : nil
        }
        try save()
    }

    func toggleFavorite(_ link: Content, now: Date = Date()) throws {
        try setFavorite([link], to: !link.isFavorite, now: now)
    }

    /// `nil` moves the links to Unsorted.
    func move(_ links: [Content], to category: Category?) throws {
        for link in links { link.category = category }
        try save()
    }

    func delete(_ links: [Content]) throws {
        for link in links { context.delete(link) }
        try save()
    }

    /// Returns false (and changes nothing) when the URL can't be read.
    @discardableResult
    func update(_ link: Content, title: String, urlString: String, note: String) throws -> Bool {
        let trimmedURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmedURL), url.scheme != nil else { return false }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        link.title = trimmedTitle.isEmpty ? nil : trimmedTitle
        link.subtitle = trimmedNote.isEmpty ? nil : trimmedNote
        if link.savedLinkUrl != url.absoluteString {
            link.savedLinkUrl = url.absoluteString
            link.domainName = MetadataService.displayDomain(for: url)
        }
        try save()
        return true
    }

    func unsortedCount() -> Int {
        let request = Content.fetchRequest()
        request.predicate = NSPredicate(format: "category == nil")
        return (try? context.count(for: request)) ?? 0
    }

    private func save() throws {
        guard context.hasChanges else { return }
        try context.save()
    }
}
