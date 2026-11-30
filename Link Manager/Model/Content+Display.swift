import Foundation

extension Content {
    /// What a row shows as its title: the page title, else the site, else the raw link.
    var displayTitle: String {
        if let title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return LinkTitle.clean(title, site: displayDomain)
        }
        if let domainName, !domainName.isEmpty { return domainName }
        return savedLinkUrl ?? "Untitled link"
    }

    var url: URL? { savedLinkUrl.flatMap(URL.init(string:)) }

    /// "instagram.com"
    var displayDomain: String {
        if let domainName, !domainName.isEmpty { return domainName }
        return url.flatMap(MetadataService.displayDomain(for:)) ?? ""
    }

    var note: String { subtitle ?? "" }
}

/// Page titles often repeat the site ("… - YouTube", "… | LinkedIn") or add labels after the
/// headline ("| Shraddha posted on the topic"). The site already shows under the title, so both
/// go. Dashes inside a real title stay.
nonisolated enum LinkTitle {
    private static let pipe = " | "
    private static let separators = [" | ", " - ", " – ", " — ", " · "]

    static func clean(_ title: String, site: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let siteName = normalized(site.split(separator: ".").first.map(String.init) ?? site)
        var parts = split(trimmed)
        while parts.count > 1, isSite(parts.last!, siteName) { parts.removeLast() }
        while parts.count > 1, isSite(parts.first!, siteName) { parts.removeFirst() }
        var result = join(parts)
        // After a "|", the rest is sections and author labels; the headline comes first.
        if let headline = result.components(separatedBy: pipe).first, headline != result,
           headline.split(separator: " ").count >= 2 {
            result = headline
        }
        return result.isEmpty ? trimmed : result
    }

    /// Pieces with the separator that came before each, so a title rebuilds as it was.
    private static func split(_ title: String) -> [(separator: String, text: String)] {
        var parts: [(String, String)] = []
        var rest = Substring(title)
        var separator = ""
        while let hit = separators.compactMap({ s in rest.range(of: s).map { ($0, s) } }).min(by: { $0.0.lowerBound < $1.0.lowerBound }) {
            parts.append((separator, String(rest[..<hit.0.lowerBound])))
            separator = hit.1
            rest = rest[hit.0.upperBound...]
        }
        parts.append((separator, String(rest)))
        return parts
    }

    private static func join(_ parts: [(separator: String, text: String)]) -> String {
        parts.enumerated().map { $0.offset == 0 ? $0.element.text : $0.element.separator + $0.element.text }.joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isSite(_ part: (separator: String, text: String), _ siteName: String) -> Bool {
        !siteName.isEmpty && normalized(part.text) == siteName
    }

    private static func normalized(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}
