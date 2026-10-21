import Combine
import CoreData
import Foundation
import SwiftUI

/// Bridge for the current screens until the redesign replaces them (plan P3–P5).
/// Categories are user-managed now: nothing here creates, moves or deletes a category
/// based on a link's website any more.
@MainActor
class LinkViewModel: ObservableObject {
    let context: NSManagedObjectContext

    @Published var categories: [Category] = []

    init(context: NSManagedObjectContext) {
        self.context = context
        fetchCategories()
        Task { await processPendingLinks() }
    }

    func refresh() async {
        // Force refresh of all objects to pick up changes from Share Extension (separate process)
        context.refreshAllObjects()
        fetchCategories()
        await processPendingLinks()
    }

    func fetchCategories() {
        categories = CategoryStore(context: context).orderedCategories()
    }

    func processPendingLinks() async {
        let request = Content.fetchRequest()
        // Links that have no title are considered pending/incomplete (from Share Extension)
        request.predicate = NSPredicate(format: "title == nil")

        do {
            let pendingLinks = try context.fetch(request)
            for link in pendingLinks {
                if let urlString = link.savedLinkUrl, let url = URL(string: urlString) {
                    await updateMetadata(for: link, url: url)
                }
            }
        } catch {
            print("Error fetching pending links: \(error)")
        }
    }

    func updateMetadata(for content: Content, url: URL) async {
        do {
            let metadata = try await MetadataService.shared.fetchMetadata(for: url)

            content.title = metadata.title
            if content.subtitle == nil || content.subtitle?.isEmpty == true {
                content.subtitle = metadata.description
            }

            let id = content.id?.uuidString ?? UUID().uuidString
            let timestamp = Int(Date().timeIntervalSince1970)
            if let imageData = metadata.imageData {
                content.thumbIconUrl = saveImageToDisk(data: imageData, name: "thumb_\(id)_\(timestamp)")
            }
            if let iconData = metadata.iconData {
                content.domainIconUrl = saveImageToDisk(data: iconData, name: "icon_\(id)_\(timestamp)")
            }

            // Uses the resolved URL (e.g. "amzn.in" → "amazon.in")
            if let domain = MetadataService.displayDomain(for: metadata.url) {
                content.domainName = domain
            }

            saveContext()
        } catch {
            print("Metadata fetch failed for \(url)")
        }
    }

    /// New links start in Unsorted.
    func addLink(url: URL, subtitle: String? = nil) async -> Content {
        let content = (try? LinkSaver(context: context).save(urls: [url], category: nil, note: subtitle).first)
            ?? Content(context: context)
        await updateMetadata(for: content, url: url)
        saveContext()
        return content
    }

    func deleteLink(_ link: Content) {
        deleteLinks([link])
    }

    func deleteLinks(_ contents: [Content]) {
        try? LinkStore(context: context).delete(contents)
        fetchCategories()
    }

    func deleteLinks(in category: Category) {
        if let contents = category.contents?.allObjects as? [Content] {
            deleteLinks(contents)
        }
    }

    /// Deletes every link; categories stay.
    func deleteAllLinks() {
        let request: NSFetchRequest<NSFetchRequestResult> = Content.fetchRequest()
        let batchDelete = NSBatchDeleteRequest(fetchRequest: request)
        do {
            try context.execute(batchDelete)
            context.reset()  // Reset context to clear cache
            fetchCategories()
        } catch {
            print("Batch delete failed: \(error)")
        }
    }

    func toggleFavorite(_ link: Content) {
        try? LinkStore(context: context).toggleFavorite(link)
    }

    func updateLink(_ content: Content, title: String, urlString: String) async {
        let urlChanged = content.savedLinkUrl != urlString
        let note = content.subtitle ?? ""
        guard (try? LinkStore(context: context).update(content, title: title, urlString: urlString, note: note)) == true else { return }
        if urlChanged, let url = URL(string: content.savedLinkUrl ?? "") {
            // Fetch updated metadata (icons, final title if user didn't set one, etc)
            await updateMetadata(for: content, url: url)
        }
        fetchCategories()
    }

    private func saveContext() {
        PersistenceController.shared.save(context: context)
    }

    private func saveImageToDisk(data: Data, name: String) -> String? {
        ImageStorageService.shared.save(data: data, name: name)
    }
}

final class ImageStorageService {
    static let shared = ImageStorageService()
    private init() {}

    func save(data: Data, name: String) -> String? {
        guard let containerURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: PersistenceController.appGroupIdentifier)
        else { return nil }

        let fileURL = containerURL.appendingPathComponent(name + ".png")
        do {
            try data.write(to: fileURL)
            return fileURL.absoluteString
        } catch {
            print("ImageStorageService: failed to save \(name) — \(error)")
            return nil
        }
    }
}
