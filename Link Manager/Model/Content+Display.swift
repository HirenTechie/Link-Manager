import Foundation

extension Content {
    /// What a row shows as its title: the page title, else the site, else the raw link.
    var displayTitle: String {
        if let title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return title }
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
