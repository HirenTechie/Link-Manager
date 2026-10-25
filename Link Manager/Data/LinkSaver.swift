import CoreData
import Foundation

/// Creates link records. Shared by the app (New link sheet) and the Share Extension so both
/// save exactly the same shape. Title and preview are filled in later by the app.
struct LinkSaver {
    let context: NSManagedObjectContext

    /// Saves `urls` in the order given; the first one sorts newest. `category: nil` means Unsorted.
    ///
    /// A link that's already saved (same address, ignoring case, a trailing "/" or "#…") isn't
    /// copied: it moves to the top and takes this save's category, note and favorite.
    @discardableResult
    func save(urls: [URL], category: Category?, note: String? = nil, favorite: Bool = false, now: Date = Date()) throws -> [Content] {
        let cleanedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let existing = Dictionary(
            ((try? context.fetch(Content.fetchRequest())) ?? []).compactMap { link in
                link.savedLinkUrl.map { (URLKey.make($0), link) }
            },
            uniquingKeysWith: { first, _ in first }
        )
        let links = urls.enumerated().map { index, url in
            let saved = existing[URLKey.make(url.absoluteString)]
            let link = saved ?? Content(context: context)
            if saved == nil {
                link.id = UUID()
                link.savedLinkUrl = url.absoluteString
                link.domainName = MetadataService.displayDomain(for: url)
            }
            // Tiny offsets keep the shared order stable when several links are saved at once.
            link.creationDate = now.addingTimeInterval(-Double(index) * 0.001)
            if favorite || saved == nil {
                link.favoritedAt = favorite ? (link.favoritedAt ?? now) : nil
                link.isFavorite = favorite
            }
            if let cleanedNote, !cleanedNote.isEmpty {
                link.subtitle = cleanedNote
            } else if saved == nil {
                link.subtitle = nil
            }
            if category != nil || saved == nil { link.category = category }
            return link
        }
        if context.hasChanges { try context.save() }
        return links
    }
}

/// Finds web links in pasted or shared text.
enum URLExtractor {
    /// http(s) links only, duplicates removed, first occurrence order kept. A link typed without
    /// "http" ("www.apple.com") becomes https, not the insecure http the detector assumes.
    static func urls(in text: String) -> [URL] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        let matches = detector.matches(in: text, range: NSRange(text.startIndex..., in: text))
        var seen = Set<String>()
        return matches.compactMap { match -> URL? in
            guard var url = match.url else { return nil }
            let typed = Range(match.range, in: text).map { text[$0].lowercased() } ?? ""
            if !typed.hasPrefix("http"), url.scheme?.lowercased() == "http",
               var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                parts.scheme = "https"
                url = parts.url ?? url
            }
            return url
        }
        .filter { url in
            guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return false }
            return seen.insert(URLKey.make(url.absoluteString)).inserted
        }
    }
}

/// Compares web addresses the way people do: http and https, "www." or not, any case in the
/// host, a trailing slash and a #fragment don't make it a different link.
nonisolated enum URLKey {
    static func make(_ string: String) -> String {
        guard var parts = URLComponents(string: string.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return string
        }
        if let scheme = parts.scheme?.lowercased() {
            parts.scheme = scheme == "http" ? "https" : scheme
        }
        if var host = parts.host?.lowercased() {
            if host.hasPrefix("www.") { host.removeFirst(4) }
            parts.host = host
        }
        parts.fragment = nil
        while parts.path.count > 1, parts.path.hasSuffix("/") { parts.path.removeLast() }
        if parts.path == "/" { parts.path = "" }
        return parts.string ?? string
    }
}
