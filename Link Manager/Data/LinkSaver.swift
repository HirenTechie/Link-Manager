import CoreData
import Foundation

/// Creates link records. Shared by the app (New link sheet) and the Share Extension so both
/// save exactly the same shape. Title and preview are filled in later by the app.
struct LinkSaver {
    let context: NSManagedObjectContext

    /// Saves `urls` in the order given; the first one sorts newest. `category: nil` means Unsorted.
    @discardableResult
    func save(urls: [URL], category: Category?, note: String? = nil, favorite: Bool = false, now: Date = Date()) throws -> [Content] {
        let cleanedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let links = urls.enumerated().map { index, url in
            let link = Content(context: context)
            link.id = UUID()
            link.savedLinkUrl = url.absoluteString
            link.domainName = MetadataService.displayDomain(for: url)
            // Tiny offsets keep the shared order stable when several links are saved at once.
            link.creationDate = now.addingTimeInterval(-Double(index) * 0.001)
            link.isFavorite = favorite
            link.favoritedAt = favorite ? now : nil
            link.subtitle = (cleanedNote?.isEmpty ?? true) ? nil : cleanedNote
            link.category = category
            return link
        }
        if context.hasChanges { try context.save() }
        return links
    }
}

/// Finds web links in pasted or shared text.
enum URLExtractor {
    /// http(s) links only, duplicates removed, first occurrence order kept.
    static func urls(in text: String) -> [URL] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        let matches = detector.matches(in: text, range: NSRange(text.startIndex..., in: text))
        var seen = Set<String>()
        return matches.compactMap(\.url).filter { url in
            guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return false }
            return seen.insert(url.absoluteString).inserted
        }
    }
}
