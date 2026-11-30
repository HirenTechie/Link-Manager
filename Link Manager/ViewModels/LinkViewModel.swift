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

    private let defaults: UserDefaults
    private var isProcessing = false
    private var needsAnotherPass = false
    private var pendingCheck: Task<Void, Never>?
    // v2: v1 also marked links whose fetch failed, so those never got a picture.
    private static let pictureTriedKey = "metadata.pictureTried.v2"

    init(context: NSManagedObjectContext, defaults: UserDefaults = .standard) {
        self.context = context
        self.defaults = defaults
        fetchCategories()
        Task { await processPendingLinks() }
    }

    func refresh() async {
        // Force refresh of all objects to pick up changes from Share Extension (separate process)
        context.refreshAllObjects()
        fetchCategories()
        // Page details come from websites; fetch them without holding up the caller.
        scheduleMetadataCheck()
    }

    func fetchCategories() {
        categories = CategoryStore(context: context).orderedCategories()
    }

    /// Fills in what links are missing: everything for a link without a title (just shared),
    /// only the picture and site name for a link that came from another device. The picture
    /// is a file on each iPhone, so it never syncs; each device fetches its own.
    func processPendingLinks() async {
        guard !isProcessing else { needsAnotherPass = true; return }
        isProcessing = true
        defer { isProcessing = false }
        await refreshYouTubePicturesOnce()
        repeat {
            needsAnotherPass = false
            let work = MetadataBackfill.pending(in: context, tried: pictureTried)
            for link in work.untitled {
                guard let url = link.savedLinkUrl.flatMap(URL.init(string:)) else { continue }
                await updateMetadata(for: link, url: url)
                if link.title != nil { markPictureTried(link) }
            }
            for link in work.withoutPicture {
                guard let url = link.savedLinkUrl.flatMap(URL.init(string:)) else { continue }
                // Only once the site answered: a dropped connection tries again later.
                if await updatePicture(for: link, url: url) { markPictureTried(link) }
            }
        } while needsAnotherPass
    }

    /// Pictures saved before have YouTube's printed play button; fetch the clean ones once.
    private func refreshYouTubePicturesOnce() async {
        let key = "youtubePicturesCleaned"
        guard !defaults.bool(forKey: key) else { return }
        let links = ((try? context.fetch(Content.fetchRequest())) ?? []).filter { link in
            link.thumbIconUrl != nil && link.url.flatMap(YouTubeVideo.id(from:)) != nil
        }
        var allAnswered = true
        for link in links {
            guard let url = link.url else { continue }
            if await !updatePicture(for: link, url: url) { allAnswered = false }
        }
        if allAnswered { defaults.set(true, forKey: key) }
    }

    /// Waits a moment so a batch of saves (a sync bringing in links) becomes one pass.
    func scheduleMetadataCheck() {
        pendingCheck?.cancel()
        pendingCheck = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            await processPendingLinks()
        }
    }

    /// Only the picture and site name: the title and note came from the account and stay.
    /// Returns false when the site couldn't be reached.
    private func updatePicture(for content: Content, url: URL) async -> Bool {
        guard let metadata = try? await MetadataService.shared.fetchMetadata(for: url) else { return false }
        if let imageData = metadata.imageData {
            let id = content.id?.uuidString ?? UUID().uuidString
            content.thumbIconUrl = ThumbnailStore.save(imageData, name: "thumb_\(id)_\(Int(Date().timeIntervalSince1970))")
        }
        if let domain = MetadataService.displayDomain(for: metadata.url) { content.domainName = domain }
        if context.hasChanges { saveContext() }
        return true
    }

    private var pictureTried: Set<String> {
        Set(defaults.stringArray(forKey: Self.pictureTriedKey) ?? [])
    }

    private func markPictureTried(_ link: Content) {
        guard let id = link.id?.uuidString else { return }
        defaults.set(Array(pictureTried.union([id])), forKey: Self.pictureTriedKey)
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
                content.thumbIconUrl = ThumbnailStore.save(imageData, name: "thumb_\(id)_\(timestamp)")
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
}

/// Which links still need their page details.
@MainActor
enum MetadataBackfill {
    struct Work {
        /// Just shared: no title yet, so fetch everything.
        var untitled: [Content]
        /// From another device: has its title, but this iPhone has no picture for it yet.
        var withoutPicture: [Content]
    }

    /// - Parameter tried: links already asked for a picture; some sites have none.
    static func pending(in context: NSManagedObjectContext, tried: Set<String>) -> Work {
        let request = Content.fetchRequest()
        request.predicate = NSPredicate(format: "title == nil OR thumbIconUrl == nil")
        let links = (try? context.fetch(request)) ?? []
        return Work(
            untitled: links.filter { $0.title == nil },
            withoutPicture: links.filter { $0.title != nil && !tried.contains($0.id?.uuidString ?? "") }
        )
    }
}
